varying vec2 vUv;

uniform vec2 u_center;
uniform float u_zoom;
uniform int u_maxIterations;
uniform vec2 u_resolution;
uniform int u_mode; // 0 = Mandelbrot, 1 = Julia
uniform vec2 u_juliaC; // Julia set constant

#ifdef GL_FRAGMENT_PRECISION_HIGH
    precision highp float;
#else
    precision mediump float;
#endif

// Simple hash function for pseudo-random numbers
float hash(vec2 p) {
    return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);
}

// Generate starfield background (optimized - reduced iterations)
vec3 getStarfield(vec2 uv) {
    vec3 spaceColor = vec3(0.01, 0.01, 0.05); // Deep space blue-black

    // Reduced from 4 to 2 iterations for better performance
    for(float scale = 1.0; scale <= 2.0; scale += 1.0) {
        vec2 starCoord = uv * 30.0 * scale;
        vec2 gridPos = floor(starCoord);
        float starHash = hash(gridPos);

        // Only some grid cells have stars
        if(starHash > 0.96) { // Slightly fewer stars
            vec2 starCenter = gridPos + vec2(hash(gridPos + vec2(1.0, 0.0)), hash(gridPos + vec2(0.0, 1.0)));
            vec2 localPos = starCoord - starCenter;
            float dist = length(localPos);

            // Star brightness and size variation
            float brightness = (starHash - 0.96) * 25.0;
            float size = 0.05 + hash(gridPos + vec2(2.0)) * 0.1;

            if(dist < size) {
                float intensity = (1.0 - dist / size) * brightness;
                vec3 starColor = vec3(0.9 + hash(gridPos + vec2(3.0)) * 0.1,
                                     0.9 + hash(gridPos + vec2(4.0)) * 0.1,
                                     1.0);
                spaceColor += starColor * intensity;
            }
        }
    }

    return spaceColor;
}

// Convert iteration count to color with depth-based gradient
vec3 getColor(int iterations, int maxIter, float magnitude, vec2 uv) {
    if (iterations == maxIter) {
        return vec3(0.0, 0.0, 0.0); // Black for inside the set
    }

    // Smooth coloring using continuous potential for smooth gradients
    float smoothIter = float(iterations);
    if (magnitude > 0.0) {
        smoothIter = smoothIter + 1.0 - log(log(magnitude)) / log(2.0);
    }

    // Normalize to 0-1 range based on iteration depth
    float t = smoothIter / float(maxIter);

    // Create repeating gradient that cycles through colors
    float cycleSpeed = 5.0;
    float phase = fract(t * cycleSpeed);

    vec3 color;

    // Blue to cyan to yellow to green gradient (matching reference image)
    if (phase < 0.25) {
        vec3 darkBlue = vec3(0.0, 0.0, 0.4);
        vec3 blue = vec3(0.1, 0.3, 0.9);
        color = mix(darkBlue, blue, phase / 0.25);
    } else if (phase < 0.5) {
        vec3 blue = vec3(0.1, 0.3, 0.9);
        vec3 cyan = vec3(0.2, 0.7, 1.0);
        color = mix(blue, cyan, (phase - 0.25) / 0.25);
    } else if (phase < 0.75) {
        vec3 cyan = vec3(0.2, 0.7, 1.0);
        vec3 yellow = vec3(0.8, 1.0, 0.3);
        color = mix(cyan, yellow, (phase - 0.5) / 0.25);
    } else {
        vec3 yellow = vec3(0.8, 1.0, 0.3);
        vec3 green = vec3(0.2, 0.8, 0.3);
        color = mix(yellow, green, (phase - 0.75) / 0.25);
    }

    // Add brightness variation based on iteration depth
    float brightness = 0.8 + 0.2 * (1.0 - t);
    color *= brightness;

    return color;
}

void main() {
    // Map pixel coordinates to complex plane
    vec2 pixelPos = u_center + (vUv - 0.5) * u_zoom * vec2(u_resolution.x / u_resolution.y, 1.0);

    // Set z0 and c based on mode
    vec2 z, c;
    if(u_mode == 0) {
        // Mandelbrot: z0 = 0, c = pixel position
        z = vec2(0.0, 0.0);
        c = pixelPos;
    } else {
        // Julia: z0 = pixel position, c = constant
        z = pixelPos;
        c = u_juliaC;
    }

    int iterations = 0;
    float magnitude = 0.0;

    // Use actual u_maxIterations instead of hard-coded 3000
    // Also use magnitude squared for faster calculation
    float magnitudeSq = 0.0;
    const float ESCAPE_THRESHOLD_SQ = 4.0; // 2.0 * 2.0

    for(int i = 0; i < 2500; i++) {
        if(i >= u_maxIterations) break;

        // z^2 = (a + bi)^2 = a^2 - b^2 + 2abi
        float x = z.x * z.x - z.y * z.y + c.x;
        float y = 2.0 * z.x * z.y + c.y;

        z = vec2(x, y);
        magnitudeSq = z.x * z.x + z.y * z.y;

        // Check if escaped (|z|^2 > 4) - faster than sqrt
        if(magnitudeSq > ESCAPE_THRESHOLD_SQ) {
            iterations = i;
            magnitude = sqrt(magnitudeSq);
            break;
        }

        iterations = i + 1;
    }

    // Calculate magnitude only if not escaped (for smooth coloring)
    if(iterations == u_maxIterations && magnitudeSq > 0.0) {
        magnitude = sqrt(magnitudeSq);
    }

    // Get color based on iteration count
    vec3 color = getColor(iterations, u_maxIterations, magnitude, vUv);

    // Add starfield background where points escape quickly (far from the set)
    float escapeSpeed = float(iterations) / float(u_maxIterations);
    if(escapeSpeed < 0.3) {
        vec3 stars = getStarfield(pixelPos);
        color = mix(stars, color, escapeSpeed * 3.0);
    }

    gl_FragColor = vec4(color, 1.0);
}
