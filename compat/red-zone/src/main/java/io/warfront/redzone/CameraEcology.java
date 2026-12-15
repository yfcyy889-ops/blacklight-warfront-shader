package io.warfront.redzone;

import com.codex.blacklight.city.CityEcology;
import com.codex.blacklight.city.CityEcologyData;
import com.codex.blacklight.city.DistrictThreat;
import com.codex.blacklight.client.CityMassingData;
import com.codex.blacklight.client.CrisisAtmosphereSystem;
import com.codex.blacklight.client.TacticalCameraController;
import com.codex.blacklight.infection.BuildingInfectionData;
import com.codex.blacklight.infection.OutbreakData;
import com.codex.blacklight.infection.WorldOutbreakSystem;
import com.codex.blacklight.network.TheaterSkylinePayload;
import com.codex.blacklight.registry.ModBlocks;
import com.mojang.logging.LogUtils;
import net.minecraft.client.Minecraft;
import net.minecraft.client.multiplayer.ClientLevel;
import net.minecraft.client.server.IntegratedServer;
import net.minecraft.core.BlockPos;
import net.minecraft.resources.ResourceKey;
import net.minecraft.server.level.ServerLevel;
import net.minecraft.world.level.Level;
import net.minecraft.world.level.levelgen.Heightmap;
import net.minecraft.world.level.saveddata.SavedData;
import net.minecraft.world.phys.Vec3;
import org.joml.Vector4f;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.Comparator;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

public final class CameraEcology {
    private static final long REFRESH_NS = 250_000_000L, MAX_AGE_NS = 2_000_000_000L;
    private static final double SPOT_RANGE_SQ = 256.0 * 256.0;
    private static final SavedData.Factory<OutbreakData> OUTBREAK = new SavedData.Factory<>(OutbreakData::new, OutbreakData::load);
    private static final SavedData.Factory<CityEcologyData> ECOLOGY = new SavedData.Factory<>(CityEcologyData::new, CityEcologyData::load);

    private record Spot(String type, double x, double y, double z, float radius, float strength, int sourceStage) {}
    private record Snapshot(ZoneGrid grid, int stage, long tick, long at, List<Spot> spots, String state) {}
    static record Frame(int valid, int zone, int stage, int viewMode, float weight, Vector4f[] spots, Vector4f strengths) {
        static Frame withoutSpots(int valid, int zone, int stage, int viewMode, float weight) {
            Vector4f[] slots = new Vector4f[4];
            Arrays.setAll(slots, i -> new Vector4f(0F));
            return new Frame(valid, zone, stage, viewMode, weight, slots, new Vector4f(0F));
        }
    }
    private static final Frame OFF = Frame.withoutSpots(0, 0, 0, 0, 0);

    private static final class Session {
        final ClientLevel client;
        final IntegratedServer server;
        final ResourceKey<Level> dimension;
        volatile Snapshot answer;
        volatile boolean pending;
        boolean errorLogged;
        long nextRequest;
        int requestedX, requestedZ;

        Session(ClientLevel client, IntegratedServer server) {
            this.client = client;
            this.server = server;
            this.dimension = client.dimension();
        }
    }

    private static Session session;
    private static int lastId;
    private static Frame current = OFF;
    private static Vec3 currentEye = Vec3.ZERO;
    private static Snapshot currentAnswer;
    private static String status = "uninitialised";
    private static boolean sampled;
    private CameraEcology() {}

    public static void reset() {
        session = null;
        sampled = false;
        current = OFF;
        currentEye = Vec3.ZERO;
        currentAnswer = null;
        status = "reset";
    }

    private static Frame off(String why) {
        status = why;
        current = OFF;
        return current;
    }

    static Frame frame(int id) {
        Minecraft mc = Minecraft.getInstance();
        var server = mc.getSingleplayerServer();
        if (server == null || server.isPublished() || mc.level == null || mc.player == null) {
            reset();
            return off("no-private-integrated-world");
        }
        if (session == null || session.client != mc.level || session.server != server) {
            reset();
            session = new Session(mc.level, server);
        }
        if (sampled && lastId == id) return current;
        sampled = true;
        lastId = id;
        var camera = mc.gameRenderer.getMainCamera();
        if (!camera.isInitialized()) return off("camera-uninitialised");
        currentEye = camera.getPosition();
        if (CrisisAtmosphereSystem.shouldYieldToSpecialView(mc)) return off("special-vision");
        var pos = BlockPos.containing(currentEye);
        long now = System.nanoTime();
        var answer = session.answer;
        boolean moved = Math.abs((long) pos.getX() - session.requestedX) > 4 || Math.abs((long) pos.getZ() - session.requestedZ) > 4;
        if (!session.pending && (now >= session.nextRequest || moved)) request(session, pos, currentEye, now);
        currentAnswer = answer;
        if (answer == null) return off("awaiting-server");
        if (now - answer.at() > MAX_AGE_NS) return off("expired");
        if (answer.grid() == null) return off(answer.state());
        int zone = answer.grid().at(pos.getX(), pos.getZ());
        if (zone < 0) return off("outside-confirmed-columns");
        status = "ok";
        int mode = switch (TacticalCameraController.mode()) {
            case MILITARY_RTS -> 1;
            case FLYER_PROJECTION -> 2;
            case MILITARY_DRONE -> 3;
            case DIRECTOR_DRONE -> 4;
            default -> 0;
        };
        float weight = answer.grid().redWeight(currentEye.x, currentEye.z);
        Frame result = Frame.withoutSpots(1, zone, answer.stage(), mode, weight);
        if (zone == 2) {
            for (int i = 0; i < answer.spots().size(); i++) {
                Spot s = answer.spots().get(i);
                result.spots()[i].set((float) (s.x() - currentEye.x), (float) (s.y() - currentEye.y),
                        (float) (s.z() - currentEye.z), s.radius());
                result.strengths().setComponent(i, s.strength());
            }
        }
        current = result;
        return current;
    }

    private static void request(Session target, BlockPos pos, Vec3 eye, long now) {
        var sky = CityMassingData.skyline();
        List<TheaterSkylinePayload.Hotspot> spore = sky == null ? List.of() : sky.hotspots().stream()
                .filter(s -> s.kind() == TheaterSkylinePayload.HOTSPOT_RED_SPORE && s.intensity() > 0).toList();
        target.pending = true;
        target.nextRequest = now + REFRESH_NS;
        target.requestedX = pos.getX();
        target.requestedZ = pos.getZ();
        // Only immutable view input crosses threads. Replaced sessions can never publish to the new world.
        target.server.execute(() -> {
            try {
                ServerLevel level = target.server.getLevel(target.dimension);
                target.answer = level == null ? unavailable(-1, "dimension-gone") : sample(level, pos, eye, spore);
            } catch (RuntimeException error) {
                target.answer = unavailable(-1, "server-query-failed");
                if (!target.errorLogged) {
                    LogUtils.getLogger().warn("Warfront ecology sampling failed for {}", target.dimension.location(), error);
                    target.errorLogged = true;
                }
            } finally {
                target.pending = false;
            }
        });
    }

    private static Snapshot unavailable(long tick, String why) {
        return new Snapshot(null, 0, tick, System.nanoTime(), List.of(), why);
    }

    private static int nativeZone(ServerLevel level, BlockPos pos, boolean recorded) {
        if (recorded) return CityEcology.zone(level, pos).ordinal();
        // The pinned native unobserved branch uses these same public functions.
        // Calling CityEcology.zone before a storage record exists would allocate that record.
        if (WorldOutbreakSystem.sanctuary(level, pos)) return DistrictThreat.Zone.GREEN.ordinal();
        return authoredZone(CityEcology.authoredStage(level, pos));
    }

    static int authoredZone(int stage) {
        return DistrictThreat.zone(DistrictThreat.Zone.GREEN, DistrictThreat.seed(stage)).ordinal();
    }

    private static Snapshot sample(ServerLevel level, BlockPos center, Vec3 eye, List<TheaterSkylinePayload.Hotspot> spore) {
        if (!level.getServer().isSameThread()) throw new IllegalStateException("Ecology must run on the server thread");
        long tick = level.getGameTime();
        if (level.getChunkSource().getChunkNow(center.getX() >> 4, center.getZ() >> 4) == null)
            return unavailable(tick, "camera-chunk-unloaded");
        // Native getters use computeIfAbsent. Check with a read-only lookup first so observing a new save cannot create data.
        var outbreak = level.getServer().overworld().getDataStorage().get(OUTBREAK, "blacklight_outbreak");
        if (outbreak == null || !outbreak.active() || !WorldOutbreakSystem.active(level))
            return unavailable(tick, "outbreak-inactive");
        boolean recorded = level.getDataStorage().get(ECOLOGY, "blacklight_city_ecology") != null;
        byte[] zones = new byte[ZoneGrid.WIDTH * ZoneGrid.WIDTH];
        Arrays.fill(zones, (byte) -1);
        for (int dz = -ZoneGrid.RADIUS; dz <= ZoneGrid.RADIUS; dz++) {
            for (int dx = -ZoneGrid.RADIUS; dx <= ZoneGrid.RADIUS; dx++) {
                var p = center.offset(dx, 0, dz);
                if (level.getChunkSource().getChunkNow(p.getX() >> 4, p.getZ() >> 4) != null)
                    zones[(dz + ZoneGrid.RADIUS) * ZoneGrid.WIDTH + dx + ZoneGrid.RADIUS] = (byte) nativeZone(level, p, recorded);
            }
        }
        var grid = new ZoneGrid(center.getX(), center.getZ(), zones);
        var spots = new ArrayList<Spot>();
        var infection = BuildingInfectionData.getIfPresent(level);
        if (infection != null) for (var colony : infection.colonies) {
            var p = colony.origin;
            if (colony.dead || p.distToCenterSqr(eye) > SPOT_RANGE_SQ) continue;
            var chunk = level.getChunkSource().getChunkNow(p.getX() >> 4, p.getZ() >> 4);
            if (chunk == null || !chunk.getBlockState(p).is(ModBlocks.BUILDING_CORE.get())) continue;
            if (nativeZone(level, p, recorded) != 2) continue;
            int stage = Math.clamp(colony.stage, 0, 3);
            spots.add(new Spot("colony", p.getX() + 0.5, p.getY(), p.getZ() + 0.5, 10 + 4 * stage,
                    0.55F + 0.15F * stage, colony.stage));
        }
        for (var h : spore) {
            if (eye.distanceToSqr(h.x() + 0.5, h.y(), h.z() + 0.5) > SPOT_RANGE_SQ) continue;
            var chunk = level.getChunkSource().getChunkNow(h.x() >> 4, h.z() >> 4);
            if (chunk == null) continue;
            int y = chunk.getHeight(Heightmap.Types.WORLD_SURFACE, h.x() & 15, h.z() & 15) + 1;
            if (nativeZone(level, new BlockPos(h.x(), y, h.z()), recorded) != 2) continue;
            float strength = Math.clamp(h.intensity(), 0, 100) / 100F;
            spots.add(new Spot("territory-spore", h.x() + 0.5, y, h.z() + 0.5, 14 + 14 * strength, strength, -1));
        }
        spots.sort(Comparator.comparingDouble(s -> eye.distanceToSqr(s.x(), s.y(), s.z())));
        return new Snapshot(grid, WorldOutbreakSystem.stage(level), tick, System.nanoTime(),
                List.copyOf(spots.subList(0, Math.min(4, spots.size()))), "ok");
    }

    /** Inspect the immutable server sample used for the most recently updated Iris frame without requesting another. */
    public static Map<String, Object> diagnostics() {
        Map<String, Object> out = new LinkedHashMap<>();
        out.put("status", status);
        out.put("dimension", session == null ? "" : session.dimension.location().toString());
        out.put("camera", List.of(currentEye.x, currentEye.y, currentEye.z));
        out.put("irisFrame", lastId);
        out.put("valid", current.valid());
        out.put("zone", current.zone());
        out.put("stage", current.stage());
        out.put("viewMode", current.viewMode());
        out.put("redWeight", current.weight());
        var s = currentAnswer;
        if (s != null) {
            out.put("serverTick", s.tick());
            out.put("sampleAgeMs", (System.nanoTime() - s.at()) / 1_000_000);
            out.put("sources", s.spots().stream().map(p -> Map.of("type", p.type(), "xyz", List.of(p.x(), p.y(), p.z()),
                    "stage", p.sourceStage(), "strength", p.strength(), "radius", p.radius())).toList());
        }
        return out;
    }
}
