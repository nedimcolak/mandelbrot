<script>
  import { onMount } from 'svelte';
  // Tree-shake Three.js - import only what we need
  import {
    Scene,
    OrthographicCamera,
    WebGLRenderer,
    ShaderMaterial,
    PlaneGeometry,
    Mesh,
    Vector2
  } from 'three';
  import vertexShader from './shaders/vertex.glsl?raw';
  import fragmentShader from './shaders/fragment.glsl?raw';

  // Lazy-load Tone.js only when audio is enabled
  let Tone = null;

  let canvasContainer;
  let scene, camera, renderer, material, plane;
  let width = typeof window !== 'undefined' ? window.innerWidth : 1920;
  let height = typeof window !== 'undefined' ? window.innerHeight : 1080;

  // Mandelbrot/Julia parameters
  let center = { x: -0.5, y: 0.0 };
  let zoom = 4.0;
  let maxIterations = 800;
  let mode = 0; // 0 = Mandelbrot, 1 = Julia
  let juliaC = { x: -0.4, y: 0.6 }; // Default interesting Julia constant

  // Interaction state
  let isDragging = false;
  let previousPosition = { x: 0, y: 0 };
  let isTouching = false;
  let touchDistance = 0;

  // Animation state
  let isAnimating = false;
  let animationProgress = 0;
  let animationDuration = 600;
  let animationStart = 0;
  let targetCenter = { x: center.x, y: center.y };
  let targetZoom = zoom;
  let startCenter = { x: center.x, y: center.y };
  let startZoom = zoom;

  // Audio state
  let audioEnabled = false;
  let lastNoteTime = 0;
  let noteThrottle = 100;
  let currentNotes = new Set();
  let synth, reverb;
  let notes = ['C4', 'D4', 'E4', 'G4', 'A4', 'C5', 'D5', 'E5', 'G5', 'A5'];
  let audioContextRunning = false; // Cache audio context state

  // Animation playback
  let isPlayingAnimation = false;
  let playbackDuration = 45000;
  let animationInterval = null;

  // Mobile UI state
  let showControls = false;
  let isMobile = false;

  onMount(() => {
    isMobile = /Android|webOS|iPhone|iPad|iPod|BlackBerry|IEMobile|Opera Mini/i.test(navigator.userAgent);

    try {
      // Don't load audio until enabled
      initThree();
      setupEventListeners();
      animate();
    } catch (error) {
      console.error('Initialization error:', error);
    }

    return () => {
      if (animationInterval) clearInterval(animationInterval);

      // Cleanup Three.js resources
      if (plane) {
        plane.geometry.dispose();
        if (plane.material) plane.material.dispose();
      }
      if (renderer) {
        renderer.dispose();
        renderer.forceContextLoss();
      }

      // Cleanup audio resources
      if (synth) {
        synth.releaseAll();
        synth.disconnect();
        synth.dispose();
      }
      if (reverb) {
        reverb.disconnect();
        reverb.dispose();
      }

      // Clear scene
      if (scene) {
        scene.clear();
      }
    };
  });

  async function setupAudio() {
    if (Tone) return; // Already loaded

    // Lazy-load Tone.js
    const ToneModule = await import('tone');
    Tone = ToneModule;

    synth = new Tone.PolySynth(Tone.Synth, {
      oscillator: { type: 'triangle' },
      envelope: { attack: 0.05, decay: 0.3, sustain: 0.4, release: 0.8 }
    }).toDestination();
    synth.volume.value = -12;

    reverb = new Tone.Reverb({ decay: 2.5, wet: 0.3 }).toDestination();
    synth.connect(reverb);

    // Cache the initial audio context state
    audioContextRunning = Tone.context.state === 'running';
  }

  function getNoteForIterations(iterations, x, y) {
    if (iterations === maxIterations) return null;
    const normalizedIter = iterations / maxIterations;
    const iterationZone = Math.floor(normalizedIter * 5);
    const spatialFactor = (Math.sin(x * 10) + Math.cos(y * 10)) / 2 + 0.5;
    const baseNote = iterationZone * 2;
    const noteOffset = spatialFactor > 0.5 ? 1 : 0;
    return Math.min(baseNote + noteOffset, notes.length - 1);
  }

  async function playNote(note, duration = '8n') {
    if (!audioEnabled || !Tone) return;
    if (!audioContextRunning) {
      await Tone.start();
      audioContextRunning = true;
    }
    synth.triggerAttackRelease(note, duration);
    currentNotes.add(note);
    setTimeout(() => currentNotes.delete(note), Tone.Time(duration).toMilliseconds());
  }

  async function playSetCreation(duration = playbackDuration) {
    if (isPlayingAnimation) {
      stopAnimation();
      return;
    }
    if (!Tone) await setupAudio();
    if (!audioContextRunning) {
      await Tone.start();
      audioContextRunning = true;
    }
    isPlayingAnimation = true;

    const samplesX = 20;
    const samplesY = 15;
    const totalSamples = samplesX * samplesY;
    const timePerSample = duration / totalSamples;
    let sampleIndex = 0;

    animationInterval = setInterval(() => {
      if (sampleIndex >= totalSamples || !isPlayingAnimation) {
        stopAnimation();
        return;
      }
      const x = (sampleIndex % samplesX) / samplesX;
      const y = Math.floor(sampleIndex / samplesX) / samplesY;
      const mouseX = (x - 0.5) * zoom * (width / height);
      const mouseY = -(y - 0.5) * zoom;
      const cx = center.x + mouseX;
      const cy = center.y + mouseY;
      const iterations = calculateIterations(cx, cy);
      const noteIndex = getNoteForIterations(iterations, cx, cy);
      if (noteIndex !== null) playNote(notes[noteIndex], '16n');
      sampleIndex++;
    }, timePerSample);
  }

  async function playLeftToRight(duration = playbackDuration) {
    if (isPlayingAnimation) {
      stopAnimation();
      return;
    }
    if (!Tone) await setupAudio();
    if (!audioContextRunning) {
      await Tone.start();
      audioContextRunning = true;
    }
    isPlayingAnimation = true;

    const samplesX = 40;
    const samplesYPerLine = 10;
    const timePerLine = duration / samplesX;
    let lineIndex = 0;

    animationInterval = setInterval(() => {
      if (lineIndex >= samplesX || !isPlayingAnimation) {
        stopAnimation();
        return;
      }
      const x = lineIndex / samplesX;
      const notesToPlay = [];
      for (let i = 0; i < samplesYPerLine; i++) {
        const y = i / samplesYPerLine;
        const mouseX = (x - 0.5) * zoom * (width / height);
        const mouseY = -(y - 0.5) * zoom;
        const cx = center.x + mouseX;
        const cy = center.y + mouseY;
        const iterations = calculateIterations(cx, cy);
        const noteIndex = getNoteForIterations(iterations, cx, cy);
        if (noteIndex !== null) notesToPlay.push(notes[noteIndex]);
      }
      if (notesToPlay.length > 0) {
        const uniqueNotes = [...new Set(notesToPlay)];
        uniqueNotes.forEach(note => playNote(note, '8n'));
      }
      lineIndex++;
    }, timePerLine);
  }

  function stopAnimation() {
    isPlayingAnimation = false;
    if (animationInterval) {
      clearInterval(animationInterval);
      animationInterval = null;
    }
    if (synth) synth.releaseAll();
  }

  function calculateIterations(cx, cy) {
    let zx = 0, zy = 0;
    let iterations = 0;
    for (let i = 0; i < maxIterations; i++) {
      const x = zx * zx - zy * zy + cx;
      const y = 2 * zx * zy + cy;
      zx = x;
      zy = y;
      const magnitude = Math.sqrt(zx * zx + zy * zy);
      if (magnitude > 2.0) {
        iterations = i;
        break;
      }
      iterations = i + 1;
    }
    return iterations;
  }

  function initThree() {
    if (!canvasContainer) {
      console.error('Canvas container not found');
      return;
    }

    console.log('Initializing Three.js...');
    console.log('Vertex shader length:', vertexShader?.length);
    console.log('Fragment shader length:', fragmentShader?.length);

    scene = new Scene();
    camera = new OrthographicCamera(-1, 1, 1, -1, 0.1, 10);
    camera.position.z = 1;

    renderer = new WebGLRenderer({ antialias: true, powerPreference: 'high-performance' });
    renderer.setSize(width, height);
    renderer.setPixelRatio(Math.min(window.devicePixelRatio, 2)); // Cap at 2x for performance
    canvasContainer.appendChild(renderer.domElement);

    material = new ShaderMaterial({
      vertexShader,
      fragmentShader,
      uniforms: {
        u_center: { value: new Vector2(center.x, center.y) },
        u_zoom: { value: zoom },
        u_maxIterations: { value: maxIterations },
        u_resolution: { value: new Vector2(width, height) },
        u_mode: { value: mode },
        u_juliaC: { value: new Vector2(juliaC.x, juliaC.y) }
      }
    });

    const geometry = new PlaneGeometry(2, 2);
    plane = new Mesh(geometry, material);
    scene.add(plane);

    console.log('Three.js initialized successfully');
  }

  function setupEventListeners() {
    // Mouse events
    const canvas = renderer.domElement;

    canvas.addEventListener('mousedown', handlePointerDown);
    canvas.addEventListener('mousemove', handlePointerMove);
    canvas.addEventListener('mouseup', handlePointerEnd);
    canvas.addEventListener('mouseleave', handlePointerEnd);
    canvas.addEventListener('wheel', handleWheel, { passive: false });
    canvas.addEventListener('dblclick', handleDoubleClick);

    // Touch events
    canvas.addEventListener('touchstart', handleTouchStart, { passive: false });
    canvas.addEventListener('touchmove', handleTouchMove, { passive: false });
    canvas.addEventListener('touchend', handleTouchEnd);

    // Window resize
    window.addEventListener('resize', handleResize);

    // Keyboard
    window.addEventListener('keydown', handleKeyDown);
  }

  function handlePointerDown(e) {
    // Check for click (not drag) in Mandelbrot mode to select Julia constant
    if (mode === 0 && !e.shiftKey) {
      const clickPos = { x: e.clientX, y: e.clientY };
      setTimeout(() => {
        // If mouse hasn't moved much, treat as click
        const dx = Math.abs(e.clientX - clickPos.x);
        const dy = Math.abs(e.clientY - clickPos.y);
        if (dx < 5 && dy < 5 && !isDragging) {
          selectJuliaConstant(clickPos.x, clickPos.y);
        }
      }, 150);
    }
    isDragging = true;
    previousPosition = { x: e.clientX, y: e.clientY };
  }

  function selectJuliaConstant(clientX, clientY) {
    const mouseX = (clientX / width - 0.5) * zoom * (width / height);
    const mouseY = -(clientY / height - 0.5) * zoom;
    juliaC.x = center.x + mouseX;
    juliaC.y = center.y + mouseY;
    material.uniforms.u_juliaC.value.set(juliaC.x, juliaC.y);

    // Optionally switch to Julia mode
    if (mode === 0) {
      mode = 1;
      material.uniforms.u_mode.value = mode;
      // Reset view for Julia set
      center = { x: 0.0, y: 0.0 };
      zoom = 4.0;
      material.uniforms.u_center.value.set(center.x, center.y);
      material.uniforms.u_zoom.value = zoom;
    }
  }

  function handlePointerMove(e) {
    if (isDragging) {
      const deltaX = e.clientX - previousPosition.x;
      const deltaY = e.clientY - previousPosition.y;
      const aspectRatio = width / height;
      center.x -= (deltaX / width) * zoom * aspectRatio;
      center.y += (deltaY / height) * zoom;
      // Uniforms will be batched in animate() loop
      previousPosition = { x: e.clientX, y: e.clientY };
    } else if (audioEnabled) {
      const now = performance.now();
      if (now - lastNoteTime < noteThrottle) return;
      lastNoteTime = now;
      const mouseX = (e.clientX / width - 0.5) * zoom * (width / height);
      const mouseY = -(e.clientY / height - 0.5) * zoom;
      const cx = center.x + mouseX;
      const cy = center.y + mouseY;
      const iterations = calculateIterations(cx, cy);
      const noteIndex = getNoteForIterations(iterations, cx, cy);
      if (noteIndex !== null) {
        const duration = zoom < 1 ? '4n' : '8n';
        playNote(notes[noteIndex], duration);
      }
    }
  }

  function handlePointerEnd() {
    isDragging = false;
  }

  function handleTouchStart(e) {
    e.preventDefault();
    if (e.touches.length === 1) {
      isTouching = true;
      previousPosition = { x: e.touches[0].clientX, y: e.touches[0].clientY };
    } else if (e.touches.length === 2) {
      isTouching = true;
      const dx = e.touches[0].clientX - e.touches[1].clientX;
      const dy = e.touches[0].clientY - e.touches[1].clientY;
      touchDistance = Math.sqrt(dx * dx + dy * dy);
    }
  }

  function handleTouchMove(e) {
    e.preventDefault();
    if (!isTouching) return;

    if (e.touches.length === 1) {
      // Pan
      const deltaX = e.touches[0].clientX - previousPosition.x;
      const deltaY = e.touches[0].clientY - previousPosition.y;
      const aspectRatio = width / height;
      center.x -= (deltaX / width) * zoom * aspectRatio;
      center.y += (deltaY / height) * zoom;
      // Uniforms will be batched in animate() loop
      previousPosition = { x: e.touches[0].clientX, y: e.touches[0].clientY };
    } else if (e.touches.length === 2) {
      // Pinch zoom
      const dx = e.touches[0].clientX - e.touches[1].clientX;
      const dy = e.touches[0].clientY - e.touches[1].clientY;
      const newDistance = Math.sqrt(dx * dx + dy * dy);
      const scale = touchDistance / newDistance;

      // Get center point of pinch
      const centerX = (e.touches[0].clientX + e.touches[1].clientX) / 2;
      const centerY = (e.touches[0].clientY + e.touches[1].clientY) / 2;

      const mouseX = (centerX / width - 0.5) * zoom * (width / height);
      const mouseY = -(centerY / height - 0.5) * zoom;

      zoom *= scale;
      // Clamp zoom to prevent zooming out below 1.00x (zoom max is 4.0)
      zoom = Math.min(4.0, zoom);
      center.x += mouseX * (1 - scale);
      center.y += mouseY * (1 - scale);

      maxIterations = Math.min(2500, Math.floor(800 + (4.0 / zoom - 1.0) * 200));

      material.uniforms.u_zoom.value = zoom;
      material.uniforms.u_center.value.set(center.x, center.y);
      material.uniforms.u_maxIterations.value = maxIterations;

      touchDistance = newDistance;
    }
  }

  function handleTouchEnd(e) {
    if (e.touches.length === 0) {
      isTouching = false;
    } else if (e.touches.length === 1) {
      previousPosition = { x: e.touches[0].clientX, y: e.touches[0].clientY };
      isTouching = true;
    }
  }

  function handleWheel(e) {
    e.preventDefault();
    const zoomFactor = e.deltaY > 0 ? 1.1 : 0.9;
    const mouseX = (e.clientX / width - 0.5) * zoom * (width / height);
    const mouseY = -(e.clientY / height - 0.5) * zoom;
    zoom *= zoomFactor;
    // Clamp zoom to prevent zooming out below 1.00x (zoom max is 4.0)
    zoom = Math.min(4.0, zoom);
    center.x += mouseX * (1 - zoomFactor);
    center.y += mouseY * (1 - zoomFactor);
    maxIterations = Math.min(2500, Math.floor(800 + (4.0 / zoom - 1.0) * 200));
    material.uniforms.u_zoom.value = zoom;
    material.uniforms.u_center.value.set(center.x, center.y);
    material.uniforms.u_maxIterations.value = maxIterations;
  }

  function handleDoubleClick(e) {
    const mouseX = (e.clientX / width - 0.5) * zoom * (width / height);
    const mouseY = -(e.clientY / height - 0.5) * zoom;
    const zoomFactor = 0.25;
    startCenter = { x: center.x, y: center.y };
    startZoom = zoom;
    targetCenter.x = center.x + mouseX * (1 - zoomFactor);
    targetCenter.y = center.y + mouseY * (1 - zoomFactor);
    targetZoom = zoom * zoomFactor;
    isAnimating = true;
    animationStart = performance.now();
    animationProgress = 0;
  }

  // Debounced resize handler for better performance
  let resizeTimeout;
  function handleResize() {
    clearTimeout(resizeTimeout);
    resizeTimeout = setTimeout(() => {
      width = window.innerWidth;
      height = window.innerHeight;
      renderer.setSize(width, height);
      material.uniforms.u_resolution.value.set(width, height);
      needsRender = true; // Force a render after resize
    }, 100);
  }

  function handleKeyDown(e) {
    switch (e.key) {
      case '+':
      case '=':
        maxIterations = Math.min(2500, maxIterations + 50);
        material.uniforms.u_maxIterations.value = maxIterations;
        break;
      case '-':
      case '_':
        maxIterations = Math.max(100, maxIterations - 50);
        material.uniforms.u_maxIterations.value = maxIterations;
        break;
      case 'r':
      case 'R':
        reset();
        break;
      case 'j':
      case 'J':
        toggleMode();
        break;
      case 'm':
      case 'M':
        toggleAudio();
        break;
      case 'c':
      case 'C':
        if (audioEnabled) playSetCreation(playbackDuration);
        break;
      case 'l':
      case 'L':
        if (audioEnabled) playLeftToRight(playbackDuration);
        break;
      case '[':
        playbackDuration = Math.max(45000, playbackDuration - 5000);
        break;
      case ']':
        playbackDuration = Math.min(180000, playbackDuration + 5000);
        break;
      case 's':
      case 'S':
        stopAnimation();
        break;
    }
  }

  function reset() {
    if (mode === 0) {
      center = { x: -0.5, y: 0.0 };
    } else {
      center = { x: 0.0, y: 0.0 };
    }
    zoom = 4.0;
    maxIterations = 800;
    material.uniforms.u_center.value.set(center.x, center.y);
    material.uniforms.u_zoom.value = zoom;
    material.uniforms.u_maxIterations.value = maxIterations;
  }

  function toggleMode() {
    mode = mode === 0 ? 1 : 0;
    material.uniforms.u_mode.value = mode;
    reset();
  }

  async function toggleAudio() {
    audioEnabled = !audioEnabled;
    if (audioEnabled && !Tone) {
      await setupAudio();
    } else if (!audioEnabled) {
      stopAnimation();
      if (synth) synth.releaseAll();
      currentNotes.clear();
    }
  }

  async function handleAudioToggle() {
    // Called by checkbox which already toggles via bind:checked
    if (audioEnabled && !Tone) {
      await setupAudio();
    } else if (!audioEnabled) {
      stopAnimation();
      if (synth) synth.releaseAll();
      currentNotes.clear();
    }
  }

  // Track previous state for conditional rendering
  let prevCenter = { x: center.x, y: center.y };
  let prevZoom = zoom;
  let prevMaxIterations = maxIterations;
  let needsRender = true;

  function animate() {
    if (!renderer || !scene || !camera) return;

    requestAnimationFrame(animate);

    let stateChanged = false;

    if (isAnimating) {
      const currentTime = performance.now();
      const elapsed = currentTime - animationStart;
      animationProgress = Math.min(elapsed / animationDuration, 1.0);

      const easeInOut = (t) => t < 0.5 ? 2 * t * t : -1 + (4 - 2 * t) * t;
      const easedProgress = easeInOut(animationProgress);

      center.x = startCenter.x + (targetCenter.x - startCenter.x) * easedProgress;
      center.y = startCenter.y + (targetCenter.y - startCenter.y) * easedProgress;
      zoom = startZoom + (targetZoom - startZoom) * easedProgress;
      // Clamp zoom to prevent zooming out below 1.00x (zoom max is 4.0)
      zoom = Math.min(4.0, zoom);

      maxIterations = Math.min(2500, Math.floor(800 + (4.0 / zoom - 1.0) * 200));

      if (animationProgress >= 1.0) isAnimating = false;
      stateChanged = true;
    }

    // Check if state changed (from dragging or other interactions)
    if (center.x !== prevCenter.x || center.y !== prevCenter.y) {
      stateChanged = true;
      prevCenter = { x: center.x, y: center.y };
    }
    if (zoom !== prevZoom) {
      stateChanged = true;
      prevZoom = zoom;
    }
    if (maxIterations !== prevMaxIterations) {
      stateChanged = true;
      prevMaxIterations = maxIterations;
    }

    // Batch uniform updates
    if (stateChanged || needsRender) {
      material.uniforms.u_center.value.set(center.x, center.y);
      material.uniforms.u_zoom.value = zoom;
      material.uniforms.u_maxIterations.value = maxIterations;
      renderer.render(scene, camera);
      needsRender = false;
    }
  }

  $: zoomLevel = parseFloat((4.0 / zoom).toFixed(2));
  $: zoomDisplay = zoomLevel.toFixed(2);
  $: durationDisplay = `${(playbackDuration / 1000).toFixed(1)}s`;
  $: modeDisplay = mode === 0 ? 'Mandelbrot' : 'Julia';
  $: juliaCDisplay = `(${juliaC.x.toFixed(6)}, ${juliaC.y.toFixed(6)})`;
</script>

<div class="app">
  <div bind:this={canvasContainer} class="canvas-container"></div>

  <!-- Info Panel -->
  <div class="info glass" class:mobile={isMobile}>
    <h1>{modeDisplay} Set</h1>
    <div class="info-grid">
      <!-- Mode Dropdown -->
      <div class="control-group">
        <div class="control-header">
          <span class="label">Mode</span>
        </div>
        <select
          class="mode-select"
          bind:value={mode}
          on:change={() => {
            material.uniforms.u_mode.value = mode;
            reset();
          }}
        >
          <option value={0}>Mandelbrot</option>
          <option value={1}>Julia</option>
        </select>
      </div>

      {#if mode === 1}
        <div class="info-item" class:hide-on-small={isMobile}>
          <span class="label">Julia C:</span>
          <span class="value">{juliaCDisplay}</span>
        </div>
      {/if}

      <!-- Zoom Slider -->
      <div class="control-group">
        <div class="control-header">
          <span class="label">Zoom</span>
          <span class="value">{zoomDisplay}x</span>
        </div>
        <div class="slider-container">
          <input
            type="range"
            class="slider"
            min="1"
            max="250"
            step="0.5"
            value={zoomLevel}
            on:input={(e) => {
              const targetZoomLevel = parseFloat(e.target.value);
              zoom = Math.min(4.0, 4.0 / targetZoomLevel); // Clamp to prevent zoom < 1.00x
              material.uniforms.u_zoom.value = zoom;
              maxIterations = Math.min(2500, Math.floor(800 + (targetZoomLevel - 1.0) * 200));
              material.uniforms.u_maxIterations.value = maxIterations;
            }}
          />
        </div>
      </div>

      <!-- Iterations Stepper -->
      <div class="control-group">
        <div class="control-header">
          <span class="label">Iterations</span>
          <span class="value">{maxIterations}</span>
        </div>
        <div class="stepper">
          <button class="stepper-btn" on:click={() => {
            maxIterations = Math.max(100, maxIterations - 50);
            material.uniforms.u_maxIterations.value = maxIterations;
          }}>
            <span>−</span>
          </button>
          <div class="stepper-value">{maxIterations}</div>
          <button class="stepper-btn" on:click={() => {
            maxIterations = Math.min(2500, maxIterations + 50);
            material.uniforms.u_maxIterations.value = maxIterations;
          }}>
            <span>+</span>
          </button>
        </div>
      </div>

      <!-- Audio Toggle Switch -->
      <div class="control-group audio-control">
        <span class="label">Audio</span>
        <label class="switch">
          <input type="checkbox" bind:checked={audioEnabled} on:change={handleAudioToggle}>
          <span class="switch-slider"></span>
        </label>
      </div>
    </div>
  </div>

  <!-- Mobile Control Toggle -->
  {#if isMobile}
    <button class="control-toggle" on:click={() => showControls = !showControls}>
      {showControls ? '✕' : '☰'}
    </button>
  {/if}

  <!-- Controls Panel -->
  <div class="controls glass" class:mobile={isMobile} class:show={showControls || !isMobile}>
    <div class="action-buttons">
      <button class="action-btn primary" on:click={() => toggleMode()}>
        <span class="icon">🔄</span>
        <span class="text">{mode === 0 ? 'Julia' : 'Mandelbrot'}</span>
      </button>
      <button class="action-btn" on:click={() => reset()}>
        <span class="icon">↺</span>
        <span class="text">Reset</span>
      </button>
      <button class="action-btn" class:active={audioEnabled} on:click={() => toggleAudio()}>
        <span class="icon">🎵</span>
        <span class="text">Audio</span>
      </button>
    </div>

    {#if audioEnabled}
      <div class="audio-controls">
        <button class="audio-btn" class:playing={isPlayingAnimation} on:click={() => playSetCreation(playbackDuration)}>
          <span class="icon">▶️</span>
          <span class="text">Creation</span>
        </button>
        <button class="audio-btn" class:playing={isPlayingAnimation} on:click={() => playLeftToRight(playbackDuration)}>
          <span class="icon">▶️</span>
          <span class="text">L→R</span>
        </button>
        <button class="audio-btn stop" on:click={() => stopAnimation()}>
          <span class="icon">⏹️</span>
          <span class="text">Stop</span>
        </button>
      </div>
    {/if}

    {#if !isMobile}
      <div class="help-text">
        <div class="help-item">Drag to pan • Scroll to zoom</div>
        <div class="help-item">Click point to select Julia C</div>
        <div class="help-item">Press J to toggle modes</div>
      </div>
    {/if}
  </div>
</div>

<style>
  :global(*) {
    margin: 0;
    padding: 0;
    box-sizing: border-box;
  }

  :global(body) {
    overflow: hidden;
    font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', system-ui, sans-serif;
    background: #000;
    touch-action: none;
    -webkit-font-smoothing: antialiased;
    -moz-osx-font-smoothing: grayscale;
  }

  .app {
    width: 100vw;
    height: 100vh;
    position: relative;
  }

  .canvas-container {
    width: 100%;
    height: 100%;
    will-change: transform; /* Optimize compositing for GPU acceleration */
  }

  .canvas-container canvas {
    will-change: contents; /* Hint browser for WebGL canvas updates */
  }

  /* Glassmorphism base class */
  .glass {
    background: linear-gradient(
      135deg,
      rgba(255, 255, 255, 0.06) 0%,
      rgba(255, 255, 255, 0.02) 100%
    );
    backdrop-filter: blur(40px) saturate(180%);
    -webkit-backdrop-filter: blur(40px) saturate(180%);
    border: 1px solid rgba(255, 255, 255, 0.18);
    box-shadow:
      0 12px 48px 0 rgba(0, 0, 0, 0.5),
      inset 0 1px 2px 0 rgba(255, 255, 255, 0.15),
      0 0 80px 0 rgba(0, 170, 255, 0.08);
  }

  /* Info Panel */
  .info {
    position: absolute;
    top: 16px;
    left: 16px;
    color: #fff;
    padding: 16px;
    border-radius: 16px;
    font-size: 13px;
    z-index: 100;
    min-width: 260px;
    will-change: opacity; /* Optimize for glassmorphism effects */
  }

  .info.mobile {
    top: 12px;
    left: 12px;
    right: 12px;
    padding: 14px;
    font-size: 12px;
    min-width: unset;
  }

  .info h1 {
    font-size: 20px;
    font-weight: 600;
    margin-bottom: 12px;
    background: linear-gradient(135deg, #00aaff 0%, #ff66ff 100%);
    -webkit-background-clip: text;
    -webkit-text-fill-color: transparent;
    background-clip: text;
  }

  .info.mobile h1 {
    font-size: 16px;
    margin-bottom: 10px;
  }

  .info-grid {
    display: flex;
    flex-direction: column;
    gap: 8px;
  }

  .info-item {
    display: flex;
    justify-content: space-between;
    align-items: center;
    padding: 8px 12px;
    background: rgba(255, 255, 255, 0.05);
    border-radius: 8px;
    font-size: 12px;
  }

  .label {
    font-size: 11px;
    opacity: 0.8;
    font-weight: 500;
  }

  .value {
    font-weight: 600;
    color: #00aaff;
    font-size: 12px;
  }

  .value.active {
    color: #00ff88;
    text-shadow: 0 0 10px rgba(0, 255, 136, 0.5);
  }

  /* Control Group */
  .control-group {
    padding: 12px;
    background: rgba(255, 255, 255, 0.03);
    border: 1px solid rgba(255, 255, 255, 0.08);
    border-radius: 12px;
    backdrop-filter: blur(10px);
  }

  /* Mode Select Dropdown */
  .mode-select {
    width: 100%;
    padding: 10px 12px;
    background: linear-gradient(
      135deg,
      rgba(0, 170, 255, 0.15) 0%,
      rgba(138, 43, 226, 0.15) 100%
    );
    border: 1px solid rgba(0, 170, 255, 0.3);
    border-radius: 10px;
    color: #fff;
    font-family: inherit;
    font-size: 13px;
    font-weight: 600;
    cursor: pointer;
    outline: none;
    transition: all 0.3s ease;
    -webkit-appearance: none;
    -moz-appearance: none;
    appearance: none;
    background-image: url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' width='12' height='8' viewBox='0 0 12 8'%3E%3Cpath fill='%2300aaff' d='M1.41 0L6 4.59L10.59 0L12 1.41L6 7.41L0 1.41z'/%3E%3C/svg%3E");
    background-repeat: no-repeat;
    background-position: right 12px center;
    padding-right: 36px;
  }

  .mode-select:hover {
    background: linear-gradient(
      135deg,
      rgba(0, 170, 255, 0.25) 0%,
      rgba(138, 43, 226, 0.25) 100%
    );
    border-color: rgba(0, 170, 255, 0.5);
  }

  .mode-select:focus {
    border-color: rgba(0, 170, 255, 0.7);
    box-shadow: 0 0 0 3px rgba(0, 170, 255, 0.2);
  }

  .mode-select option {
    background: #1a1a2e;
    color: #fff;
    padding: 10px;
  }

  /* Audio Control Row Layout */
  .audio-control {
    display: flex;
    flex-direction: row;
    justify-content: space-between;
    align-items: center;
    padding: 12px 14px;
  }

  .audio-control .label {
    font-size: 12px;
    opacity: 0.9;
    font-weight: 500;
  }

  .control-header {
    display: flex;
    justify-content: space-between;
    align-items: center;
    margin-bottom: 8px;
  }

  /* Slider Styles */
  .slider-container {
    position: relative;
    width: 100%;
    height: 32px;
    display: flex;
    align-items: center;
  }

  .slider {
    -webkit-appearance: none;
    appearance: none;
    width: 100%;
    height: 6px;
    border-radius: 3px;
    background: linear-gradient(
      90deg,
      rgba(0, 170, 255, 0.3) 0%,
      rgba(138, 43, 226, 0.3) 100%
    );
    outline: none;
    cursor: pointer;
    position: relative;
  }

  .slider::-webkit-slider-thumb {
    -webkit-appearance: none;
    appearance: none;
    width: 20px;
    height: 20px;
    border-radius: 50%;
    background: linear-gradient(135deg, #00aaff, #ff66ff);
    cursor: pointer;
    box-shadow:
      0 2px 8px rgba(0, 170, 255, 0.4),
      0 0 0 4px rgba(255, 255, 255, 0.1);
    transition: all 0.3s ease;
  }

  .slider::-webkit-slider-thumb:hover {
    transform: scale(1.2);
    box-shadow:
      0 4px 12px rgba(0, 170, 255, 0.6),
      0 0 0 6px rgba(255, 255, 255, 0.15);
  }

  .slider::-webkit-slider-thumb:active {
    transform: scale(1.1);
  }

  .slider::-moz-range-thumb {
    width: 20px;
    height: 20px;
    border-radius: 50%;
    background: linear-gradient(135deg, #00aaff, #ff66ff);
    cursor: pointer;
    border: none;
    box-shadow:
      0 2px 8px rgba(0, 170, 255, 0.4),
      0 0 0 4px rgba(255, 255, 255, 0.1);
    transition: all 0.3s ease;
  }

  .slider::-moz-range-thumb:hover {
    transform: scale(1.2);
    box-shadow:
      0 4px 12px rgba(0, 170, 255, 0.6),
      0 0 0 6px rgba(255, 255, 255, 0.15);
  }

  .slider::-moz-range-track {
    width: 100%;
    height: 6px;
    border-radius: 3px;
    background: linear-gradient(
      90deg,
      rgba(0, 170, 255, 0.3) 0%,
      rgba(138, 43, 226, 0.3) 100%
    );
  }

  /* Stepper Styles */
  .stepper {
    display: grid;
    grid-template-columns: 1fr 2fr 1fr;
    gap: 8px;
    align-items: center;
  }

  .stepper-btn {
    width: 100%;
    height: 36px;
    border-radius: 10px;
    background: linear-gradient(
      135deg,
      rgba(255, 255, 255, 0.1) 0%,
      rgba(255, 255, 255, 0.05) 100%
    );
    border: 1px solid rgba(255, 255, 255, 0.15);
    color: #fff;
    font-size: 20px;
    font-weight: 300;
    cursor: pointer;
    transition: all 0.3s ease;
    display: flex;
    align-items: center;
    justify-content: center;
    -webkit-tap-highlight-color: transparent;
  }

  .stepper-btn:hover {
    background: linear-gradient(
      135deg,
      rgba(0, 170, 255, 0.2) 0%,
      rgba(138, 43, 226, 0.2) 100%
    );
    border-color: rgba(0, 170, 255, 0.4);
    transform: scale(1.05);
  }

  .stepper-btn:active {
    transform: scale(0.95);
  }

  .stepper-value {
    text-align: center;
    font-size: 14px;
    font-weight: 600;
    color: #00aaff;
    padding: 8px;
    background: rgba(0, 170, 255, 0.1);
    border-radius: 8px;
    border: 1px solid rgba(0, 170, 255, 0.2);
  }

  /* Toggle Switch */
  .switch {
    position: relative;
    display: inline-block;
    width: 56px;
    height: 28px;
    cursor: pointer;
  }

  .switch input {
    opacity: 0;
    width: 0;
    height: 0;
  }

  .switch-slider {
    position: absolute;
    top: 0;
    left: 0;
    right: 0;
    bottom: 0;
    background: linear-gradient(
      135deg,
      rgba(255, 255, 255, 0.1) 0%,
      rgba(255, 255, 255, 0.05) 100%
    );
    border: 1px solid rgba(255, 255, 255, 0.2);
    border-radius: 34px;
    transition: all 0.4s cubic-bezier(0.4, 0, 0.2, 1);
    box-shadow: inset 0 2px 4px rgba(0, 0, 0, 0.2);
  }

  .switch-slider:before {
    position: absolute;
    content: "";
    height: 20px;
    width: 20px;
    left: 4px;
    bottom: 3px;
    background: linear-gradient(135deg, #fff, #e0e0e0);
    border-radius: 50%;
    transition: all 0.4s cubic-bezier(0.4, 0, 0.2, 1);
    box-shadow: 0 2px 6px rgba(0, 0, 0, 0.3);
  }

  .switch input:checked + .switch-slider {
    background: linear-gradient(
      135deg,
      rgba(0, 255, 136, 0.4) 0%,
      rgba(0, 170, 255, 0.4) 100%
    );
    border-color: rgba(0, 255, 136, 0.5);
    box-shadow:
      inset 0 2px 4px rgba(0, 0, 0, 0.2),
      0 0 12px rgba(0, 255, 136, 0.4);
  }

  .switch input:checked + .switch-slider:before {
    transform: translateX(28px);
    background: linear-gradient(135deg, #00ff88, #00aaff);
    box-shadow:
      0 2px 8px rgba(0, 255, 136, 0.5),
      0 0 12px rgba(0, 255, 136, 0.3);
  }

  .switch:hover .switch-slider {
    border-color: rgba(255, 255, 255, 0.3);
  }

  /* Controls Panel */
  .controls {
    position: absolute;
    bottom: 16px;
    left: 16px;
    right: 16px;
    color: #fff;
    padding: 16px;
    border-radius: 16px;
    z-index: 100;
    max-width: 400px;
    will-change: transform; /* Optimize mobile slide animation */
  }

  .controls.mobile {
    left: 12px;
    right: 12px;
    bottom: 12px;
    padding: 14px;
    transform: translateY(calc(100% + 24px));
    transition: transform 0.4s cubic-bezier(0.4, 0, 0.2, 1);
    max-width: none;
  }

  .controls.mobile.show {
    transform: translateY(0);
  }

  .action-buttons {
    display: grid;
    grid-template-columns: repeat(3, 1fr);
    gap: 10px;
    margin-bottom: 12px;
  }

  .action-btn {
    display: flex;
    flex-direction: column;
    align-items: center;
    gap: 6px;
    padding: 14px 10px;
    background: linear-gradient(
      135deg,
      rgba(255, 255, 255, 0.12) 0%,
      rgba(255, 255, 255, 0.06) 100%
    );
    border: 1px solid rgba(255, 255, 255, 0.18);
    border-radius: 16px;
    color: #fff;
    font-family: inherit;
    font-size: 12px;
    cursor: pointer;
    transition: all 0.3s cubic-bezier(0.4, 0, 0.2, 1);
    -webkit-tap-highlight-color: transparent;
    position: relative;
    overflow: hidden;
    box-shadow:
      0 4px 16px rgba(0, 0, 0, 0.2),
      inset 0 1px 1px rgba(255, 255, 255, 0.15);
  }

  .action-btn::before {
    content: '';
    position: absolute;
    top: 0;
    left: -100%;
    width: 100%;
    height: 100%;
    background: linear-gradient(
      90deg,
      transparent,
      rgba(255, 255, 255, 0.2),
      transparent
    );
    transition: left 0.5s ease;
  }

  .action-btn:hover::before {
    left: 100%;
  }

  .action-btn .icon {
    font-size: 20px;
    filter: drop-shadow(0 2px 4px rgba(0, 0, 0, 0.3));
    transition: transform 0.3s ease;
  }

  .action-btn:hover .icon {
    transform: scale(1.1) translateY(-2px);
  }

  .action-btn .text {
    font-size: 11px;
    font-weight: 500;
    white-space: nowrap;
    letter-spacing: 0.3px;
  }

  .action-btn:hover {
    background: linear-gradient(
      135deg,
      rgba(255, 255, 255, 0.18) 0%,
      rgba(255, 255, 255, 0.1) 100%
    );
    border-color: rgba(255, 255, 255, 0.3);
    transform: translateY(-3px);
    box-shadow:
      0 8px 24px rgba(0, 0, 0, 0.3),
      inset 0 1px 1px rgba(255, 255, 255, 0.2);
  }

  .action-btn:active {
    transform: translateY(-1px) scale(0.97);
  }

  .action-btn.primary {
    background: linear-gradient(
      135deg,
      rgba(0, 170, 255, 0.3) 0%,
      rgba(138, 43, 226, 0.3) 100%
    );
    border-color: rgba(0, 170, 255, 0.5);
    box-shadow:
      0 4px 16px rgba(0, 170, 255, 0.3),
      inset 0 1px 1px rgba(255, 255, 255, 0.2);
  }

  .action-btn.primary:hover {
    background: linear-gradient(
      135deg,
      rgba(0, 170, 255, 0.4) 0%,
      rgba(138, 43, 226, 0.4) 100%
    );
    border-color: rgba(0, 170, 255, 0.7);
    box-shadow:
      0 8px 24px rgba(0, 170, 255, 0.4),
      inset 0 1px 1px rgba(255, 255, 255, 0.25);
  }

  .action-btn.active {
    background: linear-gradient(
      135deg,
      rgba(0, 255, 136, 0.3) 0%,
      rgba(0, 170, 255, 0.3) 100%
    );
    border-color: rgba(0, 255, 136, 0.5);
    box-shadow:
      0 4px 16px rgba(0, 255, 136, 0.3),
      inset 0 1px 1px rgba(255, 255, 255, 0.2);
  }

  .audio-controls {
    display: grid;
    grid-template-columns: repeat(3, 1fr);
    gap: 8px;
    margin-bottom: 12px;
  }

  .audio-btn {
    display: flex;
    flex-direction: column;
    align-items: center;
    gap: 4px;
    padding: 10px 8px;
    background: rgba(138, 43, 226, 0.15);
    border: 1px solid rgba(138, 43, 226, 0.3);
    border-radius: 10px;
    color: #fff;
    font-family: inherit;
    font-size: 11px;
    cursor: pointer;
    transition: all 0.3s ease;
    -webkit-tap-highlight-color: transparent;
  }

  .audio-btn .icon {
    font-size: 16px;
  }

  .audio-btn .text {
    font-size: 10px;
    font-weight: 500;
  }

  .audio-btn:hover {
    background: rgba(138, 43, 226, 0.25);
    border-color: rgba(138, 43, 226, 0.5);
  }

  .audio-btn:active {
    transform: scale(0.95);
  }

  .audio-btn.playing {
    background: rgba(0, 255, 136, 0.2);
    border-color: rgba(0, 255, 136, 0.4);
    animation: pulse 2s ease-in-out infinite;
  }

  .audio-btn.stop {
    background: rgba(255, 68, 68, 0.15);
    border-color: rgba(255, 68, 68, 0.3);
  }

  .audio-btn.stop:hover {
    background: rgba(255, 68, 68, 0.25);
    border-color: rgba(255, 68, 68, 0.5);
  }

  .help-text {
    display: flex;
    flex-direction: column;
    gap: 4px;
    padding-top: 8px;
    border-top: 1px solid rgba(255, 255, 255, 0.1);
  }

  .help-item {
    font-size: 10px;
    opacity: 0.7;
    line-height: 1.4;
  }

  /* Control Toggle Button */
  .control-toggle {
    position: absolute;
    bottom: 16px;
    right: 16px;
    width: 56px;
    height: 56px;
    border-radius: 50%;
    background: rgba(0, 170, 255, 0.3);
    backdrop-filter: blur(20px);
    -webkit-backdrop-filter: blur(20px);
    border: 1px solid rgba(0, 170, 255, 0.5);
    box-shadow: 0 8px 32px 0 rgba(0, 170, 255, 0.3);
    color: #fff;
    font-size: 24px;
    cursor: pointer;
    z-index: 101;
    display: flex;
    align-items: center;
    justify-content: center;
    transition: all 0.3s ease;
    -webkit-tap-highlight-color: transparent;
  }

  .control-toggle:hover {
    transform: scale(1.05);
    box-shadow: 0 12px 40px 0 rgba(0, 170, 255, 0.4);
  }

  .control-toggle:active {
    transform: scale(0.95);
  }

  .hide-on-small {
    display: block;
  }

  @keyframes pulse {
    0%, 100% {
      box-shadow: 0 0 0 0 rgba(0, 255, 136, 0.7);
    }
    50% {
      box-shadow: 0 0 0 8px rgba(0, 255, 136, 0);
    }
  }

  /* Mobile optimizations */
  @media (max-width: 480px) {
    .hide-on-small {
      display: none;
    }

    .info {
      min-width: unset;
    }

    .action-buttons {
      gap: 8px;
    }

    .action-btn {
      padding: 12px 8px;
    }

    .action-btn .icon {
      font-size: 18px;
    }

    .action-btn .text {
      font-size: 10px;
    }
  }

  /* Landscape mobile */
  @media (max-height: 500px) and (orientation: landscape) {
    .info {
      top: 8px;
      left: 8px;
      padding: 10px;
      font-size: 11px;
    }

    .info h1 {
      font-size: 14px;
      margin-bottom: 6px;
    }

    .controls {
      bottom: 8px;
      left: 8px;
      padding: 10px;
    }

    .control-toggle {
      width: 48px;
      height: 48px;
      bottom: 8px;
      right: 8px;
      font-size: 20px;
    }
  }
</style>
