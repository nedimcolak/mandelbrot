# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

Mandelbrot Set Visualizer - A GPU-accelerated 3D visualization of the Mandelbrot fractal using Three.js and WebGL shaders. The project uses vanilla JavaScript with Vite for development, avoiding frameworks like React or Vue.

## Development Commands

```bash
# Install dependencies
npm install

# Run development server (hot reload enabled)
npm run dev

# Build for production
npm run build

# Preview production build
npm run preview
```

## Architecture

### Core Components

**Main Application** ([src/main.js](src/main.js))
- `MandelbrotVisualizer` class orchestrates the entire visualization
- Manages Three.js scene, camera, renderer, and shader material
- Handles user interaction (pan, zoom, iteration adjustments)
- Updates uniforms passed to shaders in real-time

**Vertex Shader** ([src/shaders/vertex.glsl](src/shaders/vertex.glsl))
- Simple pass-through shader that maps UV coordinates
- Projects 2D plane for fragment shader processing

**Fragment Shader** ([src/shaders/fragment.glsl](src/shaders/fragment.glsl))
- GPU-accelerated Mandelbrot set calculation
- Iterates formula: z = z² + c for each pixel
- Uses escape-time algorithm to determine point membership
- Multi-gradient coloring based on iteration count
- Black pixels indicate points inside the set

### Mathematical Implementation

The Mandelbrot set is computed using the iterative formula:
- z₀ = 0
- z_{n+1} = z_n² + c

Where c is the complex number corresponding to each pixel. Points where |z| remains ≤ 2 after max iterations are in the set.

### Shader Uniforms

- `u_center`: Complex plane center point (x, y)
- `u_zoom`: Current zoom level
- `u_maxIterations`: Maximum iterations for escape-time algorithm (50-1000)
- `u_resolution`: Canvas resolution for aspect ratio correction

### User Interaction

- **Pan**: Click and drag to move around the complex plane
- **Zoom**: Mouse wheel to zoom in/out (iterations auto-adjust)
- **Double-click**: Quick zoom to mouse position
- **Keyboard**: +/- to manually adjust iterations, R to reset view

### Performance Considerations

- GPU parallelization via fragment shader enables real-time rendering
- Iteration count automatically increases when zooming for better detail
- Vite's hot module replacement for fast development iteration
