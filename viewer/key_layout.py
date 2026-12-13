"""从模型导出轻触容差和无 WebGL 渲染图使用的投影坐标。"""
from pathlib import Path
import json
import struct


site = Path(__file__).resolve().parents[1] / 'docs'
layout = {}
for file in sorted((site / 'models').glob('*.glb')):
    with file.open('rb') as handle:
        handle.seek(12)
        size, kind = struct.unpack('<I4s', handle.read(8))
        assert kind == b'JSON'
        nodes = json.loads(handle.read(size))['nodes']
    body = next(n for n in nodes if n['name'] == 'Remote')
    keys = {}
    for n in nodes:
        if not n['name'].startswith('Key_'):
            continue
        data = n['extras']
        center = [round(v, 4) for v in data['center_mm']]
        keys[n['name'][4:]] = center + [round(min(data['size_mm']) / 2, 3)]
    layout[file.stem] = {'length': body['extras']['envelope_mm'][0], 'keys': keys}
(site / 'key-layout.js').write_text('const keyLayout = ' + json.dumps(layout, indent=2) + ';\n')
