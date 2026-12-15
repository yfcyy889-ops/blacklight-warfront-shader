package io.warfront.redzone;

import kroppeb.stareval.function.Type;
import net.irisshaders.iris.gl.uniform.UniformType;
import net.irisshaders.iris.uniforms.custom.CustomUniformFixedInputUniformsHolder;

import java.util.Map;

public final class IrisContractTest {
    private static void emptySlots(CameraEcology.Frame frame) {
        for (int i = 0; i < 4; i++) {
            var spot = frame.spots()[i];
            if (spot.x != 0F || spot.y != 0F || spot.z != 0F || spot.w != 0F || frame.strengths().get(i) != 0F)
                throw new AssertionError("nonzero empty slot " + i + ": " + spot + " / " + frame.strengths());
        }
    }

    public static void main(String[] args) throws ReflectiveOperationException {
        var disabled = CameraEcology.class.getDeclaredField("OFF");
        disabled.setAccessible(true);
        emptySlots((CameraEcology.Frame) disabled.get(null));
        emptySlots(CameraEcology.Frame.withoutSpots(1, 0, 0, 0, 0F));
        var red = CameraEcology.Frame.withoutSpots(1, 2, 4, 1, 1F);
        emptySlots(red);
        red.spots()[0].set(1F, 2F, 3F, 10F);
        red.strengths().setComponent(0, 0.55F);
        if (red.spots()[3].w != 0F || red.strengths().w != 0F)
            throw new AssertionError("fourth slot inherited first source");
        emptySlots(CameraEcology.Frame.withoutSpots(1, 2, 4, 1, 1F));
        System.out.println("PASS: disabled, green, red without sources and partially populated frames keep every unused component zero");
        for (int stage = 0; stage <= 4; stage++) {
            int expected = stage == 0 ? 0 : stage == 1 ? 1 : 2;
            if (CameraEcology.authoredZone(stage) != expected) throw new AssertionError("unrecorded authored stage " + stage);
        }
        System.out.println("PASS: pinned native unrecorded ecology seed/classifier for authored stages 0..4");
        for (int reload = 0; reload < 2; reload++) {
            var builder = new CustomUniformFixedInputUniformsHolder.Builder();
            BridgeUniforms.register(builder);
            var holder = builder.build();
            for (String name : new String[]{"blEcoValid", "blEcoZone", "blEcoStage", "blViewMode"}) {
                if (holder.getType(name) != Type.Int) throw new AssertionError(name);
            }
            if (holder.getType("blRedWeight") != Type.Float) throw new AssertionError("blRedWeight");
            for (String name : new String[]{"blRedSpot0", "blRedSpot1", "blRedSpot2", "blRedSpot3", "blSpotStrength"}) {
                if (!holder.containsKey(name) || Type.convert(holder.getType(name)) != UniformType.VEC4)
                    throw new AssertionError(name);
            }
            Map<String, Object> diagnostics = CameraEcology.diagnostics();
            if (!diagnostics.get("valid").equals(0) || !diagnostics.get("redWeight").equals(0F)
                    || !diagnostics.get("status").equals("reset") || diagnostics.containsKey("serverTick"))
                throw new AssertionError(diagnostics.toString());
        }
        System.out.println("PASS: pinned Iris registered all ten GLSL types and reset cleanly on two pipeline builds");
    }
}
