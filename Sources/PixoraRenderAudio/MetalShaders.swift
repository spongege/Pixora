import Foundation
import simd

/// Uniform buffer shared between Swift and Pixora's Metal presentation shaders.
struct PixoraShaderUniforms {
    var sourceSize: SIMD2<Float>
    var outputSize: SIMD2<Float>
    var ndcScale: SIMD2<Float>
    var filterMode: UInt32
    var padding: UInt32 = 0
}

enum PixoraMetalShaders {
    static let source: String = """
    #include <metal_stdlib>
    using namespace metal;

    struct Uniforms {
        float2 sourceSize;
        float2 outputSize;
        float2 ndcScale;
        uint   filterMode;
        uint   padding;
    };

    struct VertexOut {
        float4 position [[position]];
        float2 texCoord;
    };

    vertex VertexOut pixora_vertex(
        uint vertexID [[vertex_id]],
        constant Uniforms &u [[buffer(0)]]
    ) {
        const float2 positions[4] = {
            float2(-1.0, -1.0),
            float2( 1.0, -1.0),
            float2(-1.0,  1.0),
            float2( 1.0,  1.0)
        };
        const float2 uvs[4] = {
            float2(0.0, 1.0),
            float2(1.0, 1.0),
            float2(0.0, 0.0),
            float2(1.0, 0.0)
        };
        VertexOut out;
        out.position = float4(positions[vertexID] * u.ndcScale, 0.0, 1.0);
        out.texCoord = uvs[vertexID];
        return out;
    }

    static inline float scanlineBeam(float dist, float luma) {
        float halfWidth = mix(0.30, 0.58, luma);
        float t = clamp(abs(dist) / halfWidth, 0.0, 1.0);
        float b = 1.0 - t * t;
        return b * b;
    }

    static inline float gridCoverage(float a0, float a1, float gap) {
        float s0 = a0 + 0.5 * gap;
        float s1 = a1 + 0.5 * gap;
        float g0 = floor(s0) * gap + min(fract(s0), gap);
        float g1 = floor(s1) * gap + min(fract(s1), gap);
        return 1.0 - (g1 - g0) / max(a1 - a0, 0.0001);
    }

    fragment float4 pixora_fragment(
        VertexOut in [[stage_in]],
        texture2d<float> gameTex [[texture(0)]],
        constant Uniforms &u [[buffer(0)]]
    ) {
        constexpr sampler linearSampler(mag_filter::linear, min_filter::linear, address::clamp_to_edge);
        constexpr sampler nearestSampler(mag_filter::nearest, min_filter::nearest, address::clamp_to_edge);

        float2 uv = in.texCoord;
        float2 texelPos = uv * u.sourceSize;

        // 3: Smooth bilinear
        if (u.filterMode == 3u) {
            return float4(gameTex.sample(linearSampler, uv).rgb, 1.0);
        }

        // 0: Sharp Pixel (anti-aliased crisp texels at arbitrary scale)
        if (u.filterMode == 0u) {
            float2 pixelStep = max(fwidth(texelPos), float2(0.0001));
            float2 centered = floor(texelPos) + 0.5;
            float2 offset = clamp((texelPos - centered) / pixelStep, -0.5, 0.5);
            float2 sharpUV = (centered + offset) / u.sourceSize;
            return float4(gameTex.sample(linearSampler, sharpUV).rgb, 1.0);
        }

        // 1: Retro CRT (scanline beam + RGB aperture grille + soft vignette)
        if (u.filterMode == 1u) {
            float x = texelPos.x - 0.5;
            float col = floor(x);
            float hBlend = clamp((x - col - 0.5) * 2.4 + 0.5, 0.0, 1.0);
            float y = clamp(texelPos.y, 0.5, u.sourceSize.y - 0.5);

            float2 uvL = float2(clamp(col + 0.5, 0.5, u.sourceSize.x - 0.5), y) / u.sourceSize;
            float2 uvR = float2(clamp(col + 1.5, 0.5, u.sourceSize.x - 0.5), y) / u.sourceSize;
            float3 color = mix(gameTex.sample(nearestSampler, uvL).rgb,
                               gameTex.sample(nearestSampler, uvR).rgb, hBlend);

            float rowsPerLine = (u.sourceSize.y > 300.0) ? 2.0 : 1.0;
            float sy = texelPos.y / rowsPerLine;
            float pixelH = max(fwidth(sy), 0.001);
            float luma = max(max(color.r, color.g), color.b);

            float scan = (
                scanlineBeam(fract(sy - pixelH / 3.0) - 0.5, luma) +
                scanlineBeam(fract(sy) - 0.5, luma) +
                scanlineBeam(fract(sy + pixelH / 3.0) - 0.5, luma)
            ) / 3.0;
            color *= mix(1.0, scan, 0.72);

            // Subtle aperture grille phosphor stripes
            float stripe = fmod(floor(in.position.x), 3.0);
            float3 mask = float3(
                stripe == 0.0 ? 1.0 : 0.84,
                stripe == 1.0 ? 1.0 : 0.84,
                stripe == 2.0 ? 1.0 : 0.84
            );
            color *= mask * 1.38;

            // Gentle CRT corner vignette
            float2 vig = uv * (1.0 - uv);
            float vignette = pow(clamp(vig.x * vig.y * 16.0, 0.0, 1.0), 0.14);
            color *= vignette;

            return float4(clamp(color, 0.0, 1.0), 1.0);
        }

        // 2: Handheld LCD (analytical subpixel dot-matrix grid)
        float3 color = gameTex.sample(nearestSampler, uv).rgb;
        float2 halfStep = max(fwidth(texelPos) * 0.5, float2(0.0001));
        float cov = gridCoverage(texelPos.x - halfStep.x, texelPos.x + halfStep.x, 0.16)
                  * gridCoverage(texelPos.y - halfStep.y, texelPos.y + halfStep.y, 0.16);
        float pxScale = min(u.outputSize.x / max(u.sourceSize.x, 1.0),
                            u.outputSize.y / max(u.sourceSize.y, 1.0));
        float gridFactor = mix(1.0, mix(0.74, 1.0, cov), smoothstep(1.8, 3.2, pxScale));
        return float4(color * gridFactor, 1.0);
    }
    """
}
