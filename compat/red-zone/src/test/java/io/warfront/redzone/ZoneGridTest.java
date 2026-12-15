package io.warfront.redzone;

import java.util.Arrays;

public final class ZoneGridTest {
    private static void require(boolean value) {
        if (!value) throw new AssertionError();
    }

    public static void main(String[] args) {
        byte[] zones = new byte[ZoneGrid.WIDTH * ZoneGrid.WIDTH];
        Arrays.fill(zones, (byte) 2);
        var grid = new ZoneGrid(1001, 990, zones);
        require(grid.redWeight(1001.5, 990.5) == 1);
        require(grid.at(1033, 990) < 0 && grid.redWeight(1033, 990) == 0);
        for (int z = 0; z < ZoneGrid.WIDTH; z++)
            for (int x = 0; x < ZoneGrid.RADIUS; x++) zones[z * ZoneGrid.WIDTH + x] = 0;
        require(grid.redWeight(1000.99, 990.5) == 0);
        require(grid.redWeight(1001, 990.5) == 0);
        require(grid.redWeight(1001.4, 990.5) > 0 && grid.redWeight(1002.4, 990.5) > grid.redWeight(1001.4, 990.5));
        byte[] mixed = new byte[zones.length];
        Arrays.fill(mixed, (byte) 1);
        var yellow = new ZoneGrid(-12, -5, mixed);
        require(yellow.at(-13, -5) == 1 && yellow.redWeight(-12.1, -5.2) == 0);
        mixed[ZoneGrid.RADIUS * ZoneGrid.WIDTH + ZoneGrid.RADIUS] = -1;
        require(yellow.at(-12, -5) == -1 && yellow.redWeight(-11.8, -4.9) == 0);
        System.out.println("PASS: interior, exact sanctuary border, smooth red side, yellow, negative coordinates, uncovered and unknown columns");
    }
}
