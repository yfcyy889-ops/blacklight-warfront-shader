#version 330 compatibility

out vec4 starData;

void main() {
    gl_Position = ftransform();
    starData = vec4(gl_Color.rgb, 0.0);
}
