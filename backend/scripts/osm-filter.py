"""Extrae de un archivo OSM (.pbf) los elementos de reciclaje como JSON por línea, con la forma que entiende
`src/map/normalize.ts`. Lo llama `scripts/import-osm.ts` con `python3 -I`; requiere `scripts/requirements-osm.txt`.

Uso: osm-filter.py <extracto> <salida.jsonl>
Sólo salen las etiquetas de la lista (nada de correos ni otros datos de contacto). Para vías y relaciones el punto es
el centro de su caja envolvente, igual que `out center` de Overpass. `rm` marca la Región Metropolitana (CL-RM).
"""
import json
import sys

import osmium

KEEP = {
    "amenity", "recycling_type", "shop", "industrial", "craft", "man_made", "name", "operator", "opening_hours",
    "website", "contact:website", "phone", "contact:phone", "addr:full", "addr:street", "addr:housenumber",
    "addr:city", "addr:suburb",
}


def matches(t):
    return (
        t.get("amenity") in ("recycling", "waste_transfer_station")
        or t.get("shop") == "scrap_yard"
        or t.get("industrial") in ("recycling", "scrap_yard")
        or "recycl" in t.get("craft", "")
        or "recycl" in t.get("man_made", "")
    )


def is_rm(t):
    return t.get("boundary") == "administrative" and t.get("ISO3166-2") == "CL-RM"


def tags_of(o):
    return {k: v for k, v in ((t.k, t.v) for t in o.tags) if k in KEEP or k.startswith("recycling:")}


def center(points):
    lons = [p[0] for p in points]
    lats = [p[1] for p in points]
    return round((min(lats) + max(lats)) / 2, 7), round((min(lons) + max(lons)) / 2, 7)


def inside(lon, lat, segments):
    """Regla par-impar sobre todos los segmentos del límite (exteriores e interiores)."""
    odd = False
    for (x1, y1), (x2, y2) in segments:
        if (y1 > lat) != (y2 > lat) and lon < x1 + (lat - y1) * (x2 - x1) / (y2 - y1):
            odd = not odd
    return odd


def main(source, output):
    header = osmium.io.Reader(source, osmium.osm.osm_entity_bits.NOTHING)
    timestamp = header.header().get("osmosis_replication_timestamp")
    header.close()

    # 1.ª pasada: relaciones que interesan y sus miembros.
    relations, rm_ways, way_ids, node_ids = [], set(), set(), set()
    for r in osmium.FileProcessor(source, osmium.osm.RELATION):
        if is_rm(r.tags):
            rm_ways.update(m.ref for m in r.members if m.type == "w")
        if matches(r.tags):
            members = [(m.type, m.ref) for m in r.members]
            relations.append((r.id, tags_of(r), members))
            way_ids.update(ref for kind, ref in members if kind == "w")
            node_ids.update(ref for kind, ref in members if kind == "n")

    # 2.ª pasada: nodos y vías (con las coordenadas de sus nodos).
    elements, ways, nodes, segments, skipped = [], {}, {}, [], 0
    for o in osmium.FileProcessor(source, osmium.osm.NODE | osmium.osm.WAY).with_locations():
        if o.is_node():
            if o.id in node_ids:
                nodes[o.id] = (o.location.lon, o.location.lat)
            if len(o.tags) and matches(o.tags):
                elements.append(("node", o.id, o.location.lat, o.location.lon, tags_of(o)))
            continue
        wanted = matches(o.tags)
        if not (wanted or o.id in way_ids or o.id in rm_ways):
            continue
        points = [(n.lon, n.lat) for n in o.nodes if n.location.valid()]
        if o.id in way_ids:
            ways[o.id] = points
        if o.id in rm_ways:
            segments.extend(zip(points, points[1:]))
        if wanted:
            if points:
                elements.append(("way", o.id, *center(points), tags_of(o)))
            else:
                skipped += 1

    for rid, tags, members in relations:
        points = []
        for kind, ref in members:
            if kind == "w":
                points.extend(ways.get(ref, []))
            elif kind == "n" and ref in nodes:
                points.append(nodes[ref])
        if points:
            elements.append(("relation", rid, *center(points), tags))
        else:
            skipped += 1

    with open(output, "w", encoding="utf-8") as out:
        for kind, oid, lat, lon, tags in elements:
            row = {"type": kind, "id": oid, "lat": lat, "lon": lon, "tags": tags, "rm": inside(lon, lat, segments)}
            out.write(json.dumps(row, ensure_ascii=False) + "\n")
    print(json.dumps({"timestamp": timestamp, "elements": len(elements), "skipped": skipped, "rmSegments": len(segments)}))


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
