# MiniGL

MiniGL (Mini Graphics Library) is a native 3D rendering API in DIOS, a direct port of [MiniGL for Windows](https://github.com/gecko0307/minigl). Currently it is a purely software implementation because the system lacks GPU drivers.

MiniGL provides a basic graphics pipeline and an imperative API similar to ancient OpenGL.

Feature set:

- Currently only triangles (indexed vertex buffers) can be rasterized
- Textures, with nearest-neighbour or bilinear sampling
- Blending modes: alpha, additive, modulate
- Fog
- Vertex and pixel shaders. Shader-based multitexturing, 32 texture units per pass
- User-defined frame buffers.

MiniGL API is built into ulib and available as `ulib.gfx.minigl` module.

## Functions

- `void mglInit(uint fwidth, uint fheight)` - initializes the pipeline state with given frame width and height. It is recommended to use 320x240 frame (or similar) and re-scale it to fit the target surface. Re-scaling is almost free compared to rendering in high resolutions.

- `void mglRelease()` - finalizes the pipeline state. MiniGL cannot be used after calling this function; the state must be initialized again with `mglInit`.

- `ubyte* mglColorBufferAdr()` - 

- `void mglEnable(uint option)` - 

- `void mglDisable(uint option)` - 

- `void mglSetBlendMode(uint bm)` - 

- `void mglSetClipPlanes(float znear, float zfar)` - 

- `void mglSetFogDistance(float start, float end)` - 

- `void mglSetFogColor(float r, float g, float b, float a)` - 

- `void mglClearColor(float r, float g, float b, float a)` - 

- `void mglClearDepth(float z)` - 

- `void mglSetColor(float r, float g, float b, float a)` - 

- `void mglSetModelViewMatrix(float* m)` - 

- `void mglSetProjectionMatrix(float* m)` - 

- `uint mglAddTexture()` - 

- `void mglSetTextureData(uint tex, ubyte* data, uint width, uint height, uint numChannels)` - 

- `void mglBindTexture(uint unit, uint tex)` - 

- `void mglBindVertexShader(VertexShaderEntry vsEntry)` - 

- `void mglBindPixelShader(PixelShaderEntry psEntry)` - 

- `void mglSetShaderParameter1f(uint index, float v)` - 

- `void mglSetShaderParameter4f(uint index, const(float)* vecPtr)` - 

- `uint mglAddVertexBuffer()` - 

- `void mglBindVertexBuffer(uint vb)` - 

- `void mglSetVertexBufferPositions(float* adr, uint numElements, uint len)` - 

- `void mglSetVertexBufferTexcoords(float* adr, uint numElements, uint len)` - 

- `void mglSetVertexBufferIndices(uint* adr, uint len)` - 

- `void mglDrawVertexBuffer()` - 

- `uint mglAddFrameBuffer()` - 

- `void mglBindFrameBuffer(uint fb)` - 

- `void mglSetFrameBuffer(uint width, uint height)` - 

- `void mglBlitFrameBuffer(uint fb1, uint fb2)` - 
