package io.warfront.redzone;

import net.neoforged.api.distmarker.Dist;
import net.neoforged.fml.common.Mod;
import net.neoforged.neoforge.client.event.ClientPlayerNetworkEvent;
import net.neoforged.neoforge.common.NeoForge;

@Mod(value = "warfront_red_zone", dist = Dist.CLIENT)
public final class RedZoneMod {
    public RedZoneMod() {
        NeoForge.EVENT_BUS.addListener(RedZoneMod::disconnected);
    }

    private static void disconnected(ClientPlayerNetworkEvent.LoggingOut event) {
        CameraEcology.reset();
    }
}
