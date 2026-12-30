"""Pasa los pesos ConvInteger de Kokoro de int8 a uint8: ONNX Runtime no ejecuta los primeros en CPU.

dora_convert.py RUEDA_ONNX ORIGEN DESTINO    (lo usa bin/setup-dora, que comprueba las sumas de entrada y de salida)"""
import sys
import zipfile
import numpy as np

wheel, source, target = sys.argv[1:]
pb = {}
exec(zipfile.ZipFile(wheel).read('onnx/onnx_ml_pb2.py'), pb)
with open(source, 'rb') as file:
    model = pb['ModelProto'].FromString(file.read())
graph = model.graph
weights = {i.name: i for i in graph.initializer}
nodes = [n for n in graph.node if n.op_type == 'ConvInteger']
names = {name for n in nodes for name in n.input[1::2]}
if len(nodes) != 90 or any(n.op_type != 'ConvInteger' for n in graph.node if names.intersection(n.input)):
    raise SystemExit('El modelo no tiene la estructura esperada')
for name in names:
    tensor = weights[name]
    if tensor.data_type != 3:
        raise SystemExit('Tipo de peso inesperado')
    values = np.frombuffer(tensor.raw_data, dtype=np.int8) if tensor.raw_data else np.array(tensor.int32_data, dtype=np.int32)
    tensor.ClearField('int32_data')
    tensor.raw_data = (values.astype(np.int32) + 128).astype(np.uint8).tobytes()
    tensor.data_type = 2
for info in graph.value_info:
    if info.name in names:
        info.type.tensor_type.elem_type = 2
with open(target, 'xb') as file:
    file.write(model.SerializeToString())
