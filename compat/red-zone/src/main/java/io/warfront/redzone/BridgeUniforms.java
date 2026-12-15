package io.warfront.redzone;

import net.irisshaders.iris.gl.uniform.FloatSupplier;
import net.irisshaders.iris.gl.uniform.UniformHolder;
import net.irisshaders.iris.uniforms.SystemTimeUniforms;

import static net.irisshaders.iris.gl.uniform.UniformUpdateFrequency.PER_FRAME;

public final class BridgeUniforms {
    private BridgeUniforms() {}

    private static CameraEcology.Frame frame() {
        return CameraEcology.frame(SystemTimeUniforms.COUNTER.getAsInt());
    }

    public static void register(UniformHolder uniforms) {
        CameraEcology.reset();
        uniforms.uniform1i(PER_FRAME, "blEcoValid", () -> frame().valid());
        uniforms.uniform1i(PER_FRAME, "blEcoZone", () -> frame().zone());
        uniforms.uniform1i(PER_FRAME, "blEcoStage", () -> frame().stage());
        uniforms.uniform1i(PER_FRAME, "blViewMode", () -> frame().viewMode());
        uniforms.uniform1f(PER_FRAME, "blRedWeight", (FloatSupplier) () -> frame().weight());
        for (int i = 0; i < 4; i++) {
            int slot = i;
            uniforms.uniform4f(PER_FRAME, "blRedSpot" + slot, () -> frame().spots()[slot]);
        }
        uniforms.uniform4f(PER_FRAME, "blSpotStrength", () -> frame().strengths());
    }
}
