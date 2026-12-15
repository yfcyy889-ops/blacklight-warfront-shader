package io.warfront.redzone;

/** Server answers for individual block columns, including sanctuary boundaries inside an ecology cell. */
final class ZoneGrid {
    static final int RADIUS = 10;
    static final int WIDTH = RADIUS * 2 + 1;
    private static final int FEATHER = 6;
    private final int x, z;
    private final byte[] zones;

    ZoneGrid(int x, int z, byte[] zones) {
        if (zones.length != WIDTH * WIDTH) throw new IllegalArgumentException("zone grid size");
        this.x = x;
        this.z = z;
        this.zones = zones;
    }

    int at(int worldX, int worldZ) {
        int col = worldX - x + RADIUS, row = worldZ - z + RADIUS;
        if (col < 0 || col >= WIDTH || row < 0 || row >= WIDTH) return -1;
        return zones[row * WIDTH + col];
    }

    float redWeight(double worldX, double worldZ) {
        int cx = (int) Math.floor(worldX), cz = (int) Math.floor(worldZ);
        if (at(cx, cz) != 2) return 0;
        double bestSquared = FEATHER * FEATHER;
        for (int dz = -FEATHER; dz <= FEATHER; dz++) {
            for (int dx = -FEATHER; dx <= FEATHER; dx++) {
                int tx = cx + dx, tz = cz + dz;
                if (at(tx, tz) == 2) continue;
                double gapX = Math.max(0, Math.max(tx - worldX, worldX - (tx + 1)));
                double gapZ = Math.max(0, Math.max(tz - worldZ, worldZ - (tz + 1)));
                bestSquared = Math.min(bestSquared, gapX * gapX + gapZ * gapZ);
            }
        }
        double t = Math.sqrt(bestSquared) / FEATHER;
        return (float) (t * t * (3 - 2 * t));
    }
}
