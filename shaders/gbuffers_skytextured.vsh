#version 330 compatibility

out vec2 texcoord;
out vec4 glcolor;
out vec3 viewDirOut;

void main() {
    vec4 viewPos = gl_ModelViewMatrix * gl_Vertex;
    viewDirOut = viewPos.xyz;
    texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    glcolor = gl_Color;
    gl_Position = gl_ProjectionMatrix * viewPos;
}
