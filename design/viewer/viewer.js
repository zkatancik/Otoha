import { AmbientLight, Box3, Color, DirectionalLight, Group, MathUtils, OrthographicCamera,
  PMREMGenerator, Scene, Vector3, WebGLRenderer } from 'three';
import { RoomEnvironment } from 'three/addons/environments/RoomEnvironment.js';
import { DRACOLoader } from 'three/addons/loaders/DRACOLoader.js';
import { GLTFLoader } from 'three/addons/loaders/GLTFLoader.js';

const report = state => window.webkit.messageHandlers.modelState.postMessage(state);

async function openStudio() {
  const canvas = document.querySelector('canvas');
  const renderer = new WebGLRenderer({ canvas, alpha: true, antialias: true });
  renderer.setClearColor(new Color(0), 0);
  renderer.setPixelRatio(Math.min(window.devicePixelRatio, 2));
  const scene = new Scene();
  const pmrem = new PMREMGenerator(renderer);
  const room = new RoomEnvironment();
  const lightMap = pmrem.fromScene(room, 0.025, 0.1, 100, { size: 64 });
  scene.environment = lightMap.texture;
  room.dispose();
  pmrem.dispose();
  scene.add(new AmbientLight(0xffffff, 0.7));
  const light = new DirectionalLight(0xffead6, 2.3);
  light.position.set(-2, 4, 3);
  scene.add(light);

  const decoder = new DRACOLoader();
  decoder.setDecoderPath('./').setDecoderConfig({ type: 'js' }).setWorkerLimit(1);
  const loader = new GLTFLoader().setDRACOLoader(decoder);
  const asset = await loader.loadAsync('model.glb');
  decoder.dispose();
  const bounds = new Box3().setFromObject(asset.scene);
  const size = bounds.getSize(new Vector3());
  asset.scene.position.sub(bounds.getCenter(new Vector3()));
  const turntable = new Group();
  turntable.add(asset.scene);
  scene.add(turntable);
  const camera = new OrthographicCamera(-1, 1, 1, -1, 0.001, 100);
  const radius = Math.hypot(size.x, size.z);
  const params = new URLSearchParams(location.search);
  const productView = params.get('view') === 'product';
  const rackPlate = params.has('plate') ? params.get('plate') === 'rack' : size.x > 1.9 * size.y;
  const tilt = productView ? Math.atan2(rackPlate ? 0.38 : 0.8, Math.hypot(0.52, 1.7)) : 0.26;
  const front = productView ? -Math.atan2(0.52, 1.7) : -0.36;
  let yaw = front;
  const marker = document.querySelector('#marker');
  // HK3770 fitting centres in metres, in the GLB's Y-up coordinates.
  const display = new Vector3(-0.042, 0.0905, 0.1533);
  const networkJack = new Vector3(0.164, 0.094, -0.1516);
  const point = new Vector3();
  let animation = 0;
  function draw() {
    const width = canvas.clientWidth;
    const height = canvas.clientHeight;
    if (!width || !height) return;
    const aspect = width / height;
    const span = Math.max(radius / aspect, size.y + radius * Math.sin(tilt)) * 1.045;
    camera.left = -span * aspect / 2;
    camera.right = -camera.left;
    camera.top = span / 2;
    camera.bottom = -camera.top;
    camera.position.set(0, 2 * Math.sin(tilt), 2 * Math.cos(tilt));
    camera.lookAt(0, 0, 0);
    camera.updateProjectionMatrix();
    turntable.rotation.y = yaw;
    renderer.render(scene, camera);
    if (productView) { marker.hidden = true; return; }
    const facing = Math.cos(yaw);
    const rearPanel = facing < 0;
    point.copy(rearPanel ? networkJack : display);
    asset.scene.localToWorld(point).project(camera);
    marker.style.left = ((point.x + 1) * 50) + '%';
    marker.style.top = ((1 - point.y) * 50) + '%';
    marker.hidden = false;
    marker.style.opacity = MathUtils.smoothstep(Math.abs(facing), 0.76, 0.91);
    marker.dataset.label = rearPanel ? 'LAN' : 'DISPLAY';
  }
  function cancelFrame() {
    cancelAnimationFrame(animation);
    animation = 0;
  }
  if (productView) {
    let drag;
    canvas.style.touchAction = 'pan-y';
    canvas.addEventListener('pointerdown', event => {
      cancelFrame();
      drag = { x: event.clientX, yaw, id: event.pointerId };
      canvas.setPointerCapture(event.pointerId);
    });
    canvas.addEventListener('pointermove', event => {
      if (!drag || drag.id !== event.pointerId) return;
      yaw = drag.yaw + (event.clientX - drag.x) * 2 * Math.PI / Math.max(1, canvas.clientWidth);
      if (!animation) animation = requestAnimationFrame(() => {
        animation = 0;
        draw();
      });
    });
    canvas.addEventListener('lostpointercapture', () => { drag = undefined; });
  }
  new ResizeObserver(() => {
    renderer.setSize(canvas.clientWidth, canvas.clientHeight, false);
    draw();
  }).observe(canvas);
  window.turnTo = (rear, reduceMotion) => {
    cancelFrame();
    const start = yaw;
    const target = front + (rear ? Math.PI : 0);
    const distance = Math.atan2(Math.sin(target - start), Math.cos(target - start));
    if (Math.abs(distance) < 0.0001 || reduceMotion) {
      yaw = target;
      draw();
      return;
    }
    const since = performance.now();
    function advance(now) {
      const t = MathUtils.clamp((now - since) / 400, 0, 1);
      yaw = start + distance * (1 - (1 - t) ** 3);
      draw();
      animation = t < 1 ? requestAnimationFrame(advance) : 0;
    }
    advance(since);
  };
  canvas.addEventListener('webglcontextlost', () => report('unavailable'));
  draw();
  report('ready');
}
openStudio().catch(() => report('unavailable'));
