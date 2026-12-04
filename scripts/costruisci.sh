#!/usr/bin/env bash
# =============================================================================
# TrailValley – costruzione dei pacchetti mappa offline (ADR 0004, ADR 0015)
#
# Produce, per il comprensorio e per ciascun comune:
#   base_<area>.pmtiles   mappa di base vettoriale da OpenStreetMap (build Protomaps)
#   curve_<area>.pmtiles  curve di livello ogni 25 m (direttrici ogni 100 m) da TINITALY
# e un file manifest.json che l'app legge per sapere cosa scaricare.
#
# Requisiti: pmtiles, gdal (gdalbuildvrt, gdalwarp, gdal_contour, ogr2ogr), tippecanoe, jq, python3.
# Uso: scripts/costruisci.sh <cartella_uscita>
# =============================================================================
set -euo pipefail

USCITA="${1:?cartella di uscita}"
LAVORO="$(mktemp -d)"
mkdir -p "$USCITA"
QUI="$(cd "$(dirname "$0")/.." && pwd)"

MARGINE=0.02          # gradi (~1,5-2 km) attorno a ogni comune
MARGINE_COMPRENSORIO=0.06  # ~5 km: un po' di contesto attorno al comprensorio, pacchetto ancora leggero
MAXZOOM_BASE=15
EQUIDISTANZA=25
TILE_TINITALY="w49050 w49055 w49550 w49555"   # UTM 32N: E 500-600 km, N 4900-5000 km

# Riquadro [ovest,sud,est,nord] di un GeoJSON, più il margine.
riquadro() {
  python3 - "$1" "${2:-$MARGINE}" <<'PY'
import json, sys
d = json.load(open(sys.argv[1])); m = float(sys.argv[2])
xs, ys = [], []
def scorri(c):
    if isinstance(c[0], (int, float)): xs.append(c[0]); ys.append(c[1])
    else:
        for x in c: scorri(x)
for f in d["features"]: scorri(f["geometry"]["coordinates"])
print(f"{min(xs)-m:.4f},{min(ys)-m:.4f},{max(xs)+m:.4f},{max(ys)+m:.4f}")
PY
}

BBOX_COMPRENSORIO="$(riquadro "$QUI/aree/comprensorio.geojson" "$MARGINE_COMPRENSORIO")"
echo "Riquadro del comprensorio: $BBOX_COMPRENSORIO"

# --- 1. Mappa di base da OpenStreetMap -----------------------------------------
BUILD="$(curl -sSf https://build-metadata.protomaps.dev/builds.json | jq -r '.[-1].key')"
echo "Build OpenStreetMap (Protomaps): $BUILD"
pmtiles extract "https://build.protomaps.com/$BUILD" "$USCITA/base_comprensorio.pmtiles" \
  --bbox="$BBOX_COMPRENSORIO" --maxzoom="$MAXZOOM_BASE"

# --- 1b. Mappa di base ampia, SOLO per la dashboard web -------------------------
# Il browser scarica solo la porzione visibile, quindi l'area può essere grande: così
# anche su schermi larghi attorno al comprensorio c'è mappa vera, non uno sfondo vuoto.
# Non compare nel manifesto dei pacchetti dell'app.
BBOX_VASTA="$(riquadro "$QUI/aree/comprensorio.geojson" 0.35)"
echo "Riquadro della mappa ampia (dashboard): $BBOX_VASTA"
pmtiles extract "https://build.protomaps.com/$BUILD" "$USCITA/base_dashboard.pmtiles" \
  --bbox="$BBOX_VASTA" --maxzoom=14

# --- 2. Curve di livello da TINITALY (INGV, CC BY 4.0) -------------------------
for T in $TILE_TINITALY; do
  curl -sSfL --retry 3 -o "$LAVORO/$T.zip" "https://tinitaly.pi.ingv.it/data_1.1/${T}_s10/${T}_s10.zip"
  unzip -q -o "$LAVORO/$T.zip" -d "$LAVORO/dem_$T"
done
find "$LAVORO" -iname '*.tif' > "$LAVORO/dem.txt"
gdalbuildvrt -q -input_file_list "$LAVORO/dem.txt" "$LAVORO/dem.vrt"
IFS=, read -r W S E N <<< "$BBOX_COMPRENSORIO"
gdalwarp -q -t_srs EPSG:32632 -te_srs EPSG:4326 -te "$W" "$S" "$E" "$N" -r bilinear \
  -co COMPRESS=DEFLATE "$LAVORO/dem.vrt" "$LAVORO/dem_comprensorio.tif"
gdal_contour -q -i "$EQUIDISTANZA" -a quota "$LAVORO/dem_comprensorio.tif" "$LAVORO/curve.gpkg"
ogr2ogr -f GeoJSONSeq -t_srs EPSG:4326 "$LAVORO/curve.geojsons" "$LAVORO/curve.gpkg" \
  -dialect SQLite -sql "SELECT geom, CAST(quota AS INTEGER) AS quota, (CAST(quota AS INTEGER) % 100 = 0) AS direttrice FROM contour"
tippecanoe -q -o "$USCITA/curve_comprensorio.pmtiles" -l curve -Z11 -z14 \
  --simplification=4 --no-tile-size-limit --force \
  --attribution="TINITALY/01 – INGV (CC BY 4.0)" "$LAVORO/curve.geojsons"

# --- 3. Pacchetti dei singoli comuni (ritagli del comprensorio) ----------------
for AREA in bettola farini ferriere ponte-dell-olio; do
  BB="$(riquadro "$QUI/aree/$AREA.geojson")"
  pmtiles extract "$USCITA/base_comprensorio.pmtiles"  "$USCITA/base_$AREA.pmtiles"  --bbox="$BB"
  pmtiles extract "$USCITA/curve_comprensorio.pmtiles" "$USCITA/curve_$AREA.pmtiles" --bbox="$BB"
done

# --- 4. Manifesto ---------------------------------------------------------------
python3 - "$USCITA" "$BUILD" "$QUI/aree" "$MARGINE" <<'PY'
import hashlib, json, os, sys, datetime
uscita, build, aree, margine = sys.argv[1], sys.argv[2], sys.argv[3], float(sys.argv[4])
nomi = {"comprensorio": "Intero comprensorio", "bettola": "Bettola", "farini": "Farini",
        "ferriere": "Ferriere", "ponte-dell-olio": "Ponte dell'Olio"}
def sha(p):
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for b in iter(lambda: f.read(1 << 20), b""): h.update(b)
    return h.hexdigest()
pacchetti = []
for area, nome in nomi.items():
    file = []
    for tipo in ("base", "curve"):
        p = os.path.join(uscita, f"{tipo}_{area}.pmtiles")
        file.append({"tipo": tipo, "nome": os.path.basename(p), "byte": os.path.getsize(p), "sha256": sha(p)})
    pacchetti.append({"id": area, "nome": nome, "file": file, "byte_totali": sum(x["byte"] for x in file)})
manifest = {
    "versione": datetime.date.today().isoformat(),
    "generato_il": datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds"),
    "osm_build": build,
    "equidistanza_curve_m": 25,
    "attribuzioni": ["© OpenStreetMap contributors (ODbL)", "Protomaps", "TINITALY/01 – INGV (CC BY 4.0)"],
    "pacchetti": pacchetti,
    "dashboard": {"nome": "base_dashboard.pmtiles", "byte": os.path.getsize(os.path.join(uscita, "base_dashboard.pmtiles")),
                  "sha256": sha(os.path.join(uscita, "base_dashboard.pmtiles"))},
}
json.dump(manifest, open(os.path.join(uscita, "manifest.json"), "w"), ensure_ascii=False, indent=2)
for p in pacchetti: print(f"{p['nome']:22} {p['byte_totali']/1048576:6.1f} MB")
PY
rm -rf "$LAVORO"
