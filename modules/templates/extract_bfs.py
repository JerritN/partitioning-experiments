#!/usr/bin/env python3
"""Extract nested, connected induced subgraphs from an undirected METIS graph."""

import argparse
from array import array
from dataclasses import dataclass
import json
from pathlib import Path
import random
from tempfile import TemporaryDirectory


@dataclass
class Graph:
    offsets: array
    neighbors: array
    edge_weights: array
    vertex_data: array
    fmt: int
    constraints: int

    @property
    def n(self):
        return len(self.offsets) - 1

    @property
    def vertex_fields(self):
        return self.fmt // 100 + self.constraints

    def weight(self, vertex):
        if self.constraints:
            return self.vertex_data[vertex * self.vertex_fields + self.fmt // 100]
        return 1


def read_graph(path):
    """Keep adjacency and optional METIS fields in packed arrays."""
    with path.open() as stream:
        rows = (line.strip() for line in stream if not line.lstrip().startswith('%'))
        header = next((row for row in rows if row), '').split()
        if not 2 <= len(header) <= 4:
            raise ValueError('expected a METIS header: n m [fmt [ncon]]')
        n, m = map(int, header[:2])
        fmt = int(header[2]) if len(header) >= 3 else 0
        if n < 1 or m < 0 or fmt not in (0, 1, 10, 11, 100, 101, 110, 111):
            raise ValueError('invalid METIS header')
        weighted_vertices = fmt // 10 % 10
        constraints = int(header[3]) if len(header) == 4 else weighted_vertices
        if constraints < 0 or bool(constraints) != bool(weighted_vertices):
            raise ValueError('invalid number of vertex weight constraints')
        graph = Graph(array('Q', [0]), array('I'), array('Q'), array('Q'), fmt, constraints)
        fields = graph.vertex_fields
        stride = 1 + fmt % 10
        for vertex in range(1, n + 1):
            row = next(rows, None)
            if row is None:
                raise ValueError(f'missing adjacency row for vertex {vertex}')
            values = list(map(int, row.split()))
            if len(values) < fields or (len(values) - fields) % stride:
                raise ValueError(f'incomplete fields at vertex {vertex}')
            graph.vertex_data.extend(values[:fields])
            for i in range(fields, len(values), stride):
                neighbor = values[i]
                if not 1 <= neighbor <= n or neighbor == vertex:
                    raise ValueError(f'invalid neighbor {neighbor} at vertex {vertex}')
                graph.neighbors.append(neighbor - 1)
                if stride == 2:
                    graph.edge_weights.append(values[i + 1])
            graph.offsets.append(len(graph.neighbors))
        if any(rows) or len(graph.neighbors) != 2 * m:
            raise ValueError('METIS header counts do not match adjacency data')
    return graph


def bfs_prefixes(graph, center, targets, rng):
    """Visit each hop layer in reproducibly shuffled order; yield prefix lengths."""
    seen = bytearray(graph.n)
    seen[center] = 1
    layer = [center]
    order = array('I')
    weight = depth = target_index = 0
    while layer:
        following = []
        for v in layer:
            order.append(v)
            weight += graph.weight(v)
            while weight >= targets[target_index]:
                yield targets[target_index], order, weight, depth
                target_index += 1
                if target_index == len(targets):
                    return
            for i in range(graph.offsets[v], graph.offsets[v + 1]):
                w = graph.neighbors[i]
                if not seen[w]:
                    seen[w] = 1
                    following.append(w)
        following.sort()
        rng.shuffle(following)
        layer = following
        depth += 1
    raise ValueError(f'center {center + 1}: component weight {weight} cannot reach target {targets[target_index]}')


def write_extract(directory, graph, order, coordinates, metadata):
    directory.mkdir()
    # Sorting by original ID also allows coordinates to be selected in one sequential pass.
    vertices = sorted(order)
    ids = array('I', [0]) * graph.n
    for new_id, v in enumerate(vertices, 1):
        ids[v] = new_id
    degree_sum = boundary_edges = boundary_vertices = 0
    for v in vertices:
        degree = graph.offsets[v + 1] - graph.offsets[v]
        outside = sum(ids[w] == 0 for w in graph.neighbors[graph.offsets[v]:graph.offsets[v + 1]])
        degree_sum += degree - outside
        boundary_edges += outside
        boundary_vertices += bool(outside)
    edges = degree_sum // 2
    with (directory / 'graph.metis').open('w') as stream:
        header = [len(vertices), edges]
        if graph.fmt:
            header.append(f'{graph.fmt:03d}')
        if graph.constraints > 1:
            header.append(graph.constraints)
        print(*header, file=stream)
        fields = graph.vertex_fields
        for v in vertices:
            row = list(graph.vertex_data[v * fields:(v + 1) * fields])
            for i in range(graph.offsets[v], graph.offsets[v + 1]):
                new_id = ids[graph.neighbors[i]]
                if new_id:
                    row.append(new_id)
                    if graph.fmt % 10:
                        row.append(graph.edge_weights[i])
            print(*row, file=stream)
    with (directory / 'original-ids.txt').open('w') as stream:
        stream.writelines(f'{v + 1}\n' for v in vertices)
    if coordinates:
        with coordinates.open() as source, (directory / 'coordinates.txt').open('w') as dest:
            count = 0
            for line in source:
                line = line.strip()
                if not line or line.startswith(('#', '%')):
                    continue
                count += 1
                if count <= graph.n and ids[count - 1]:
                    print(line, file=dest)
            if count != graph.n:
                raise ValueError(f'expected {graph.n} coordinate rows, found {count}')
    metadata.update(vertices=len(vertices), edges=edges, boundary_edges=boundary_edges,
                    boundary_vertices=boundary_vertices)
    (directory / 'summary.json').write_text(json.dumps(metadata, indent=2) + '\n')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('graph', type=Path)
    parser.add_argument('--seed', type=int, default=0, help='seed for center selection and BFS layer order')
    parser.add_argument('--center', type=int, help='explicit original 1-based center vertex')
    parser.add_argument('--target-weights', nargs='+', required=True, type=int,
                        help='positive targets in the first vertex weight constraint (unit weight by default)')
    parser.add_argument('--coordinates', type=Path, help='one coordinate record per vertex, in METIS order')
    parser.add_argument('--output-dir', type=Path, required=True, help='new directory, one subdirectory per target')
    args = parser.parse_args()
    targets = sorted(set(args.target_weights))
    try:
        if targets[0] <= 0 or args.output_dir.exists():
            raise ValueError('targets must be positive and output directory must be new')
        graph = read_graph(args.graph)
        center = random.Random(args.seed).randrange(graph.n) if args.center is None else args.center - 1
        rng = random.Random(f"layers:{args.seed}")
        if not 0 <= center < graph.n:
            raise ValueError(f'center must be between 1 and {graph.n}')
        args.output_dir.parent.mkdir(parents=True, exist_ok=True)
        with TemporaryDirectory(dir=args.output_dir.parent) as tmp:
            result = Path(tmp) / 'extracts'
            result.mkdir()
            for target, order, weight, depth in bfs_prefixes(graph, center, targets, rng):
                write_extract(result / str(target), graph, order, args.coordinates, dict(
                    center=center + 1, seed=args.seed, target_weight=target, achieved_weight=weight,
                    radius_hops=depth))
            result.rename(args.output_dir)
    except (ValueError, OverflowError, OSError) as exc:
        parser.exit(1, f'{parser.prog}: {exc}\n')


if __name__ == '__main__':
    main()
