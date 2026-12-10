"""Static repair of proven CC0 nail-fold crossings, before binding.

The 136 selected source vertices are a fixed engineering patch. Solve their
harmonic embedding once with the original surrounding quad vertices fixed.
This preserves source topology and the untouched exterior, but does not claim
measured nail anatomy or repair any runtime thumb/skin deformation.
"""
from pathlib import Path
import hashlib,json
import numpy as np

def repair_source_nail_folds(hand):
    root=Path(__file__).resolve().parents[2]/"Resources/Recital/Models"
    contract=json.loads((root/'source-fold-patch.json').read_text())
    sha=lambda data:hashlib.sha256(data).hexdigest()
    points=np.asarray([tuple(v.co) for v in hand.data.vertices],dtype='<f8')
    edges=np.asarray([tuple(e.vertices) for e in hand.data.edges],dtype='<i8')
    if sha(points.tobytes())!=contract['originalPointSHA256'] or sha(edges.tobytes())!=contract['originalEdgeSHA256']:
        raise RuntimeError('Source fold repair requires the exact original calibrated CC0 mesh')
    ids=contract['sourceVertexIDs'];selected=set(ids);columns={v:i for i,v in enumerate(ids)}
    neighbors=[set() for _ in points]
    for first,second in edges:neighbors[first].add(int(second));neighbors[second].add(int(first))
    matrix=np.zeros((len(ids),len(ids)),dtype=np.float64)
    boundary=np.zeros((len(ids),3),dtype=np.float64)
    for row,index in enumerate(ids):
        matrix[row,row]=len(neighbors[index])
        for neighbor in neighbors[index]:
            if neighbor in columns:matrix[row,columns[neighbor]]-=1
            else:boundary[row]+=points[neighbor]
    embedded=np.linalg.solve(matrix,boundary)
    for index,point in zip(ids,embedded):hand.data.vertices[index].co=point
    hand.data.update()
    result=np.asarray([tuple(v.co) for v in hand.data.vertices],dtype='<f8')
    exterior=sorted(set(range(len(points)))-selected)
    if not np.array_equal(points[exterior],result[exterior]):
        raise RuntimeError('Static fold repair moved an exterior source vertex')
    if sha(result.tobytes())!=contract['repairedPointSHA256']:
        raise RuntimeError('Static fold repair differs from the reviewed source candidate')
    delta=np.linalg.norm(result-points,axis=1)*1000
    return {'method':__doc__,'contractSHA256':sha((root/'source-fold-patch.json').read_bytes()),
        'scriptSHA256':sha(Path(__file__).read_bytes()),'verticesChanged':int(sum(delta>0)),
        'maximumDisplacementMM':float(delta.max()),'outsidePatchMaximumDisplacementMM':0.,
        'originalPointSHA256':contract['originalPointSHA256'],
        'repairedPointSHA256':contract['repairedPointSHA256'],
        'sourceVertexIDs':ids,'runtimeCorrection':False,'physiologicalCalibration':False}
