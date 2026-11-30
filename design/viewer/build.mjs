import { build } from 'esbuild';
import { copyFile, mkdir } from 'node:fs/promises';
const output = '../../ios/Otoha/ModelViewer';
await mkdir(output, { recursive: true });
await build({ entryPoints: ['viewer.js'], bundle: true, minify: true, target: 'safari17',
  outfile: output + '/studio.js', legalComments: 'eof' });
await copyFile('node_modules/three/examples/jsm/libs/draco/gltf/draco_decoder.js', output + '/draco_decoder.js');
await copyFile('node_modules/three/LICENSE', output + '/Three-LICENSE.txt');
