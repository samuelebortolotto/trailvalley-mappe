# TrailValley – mappe offline del Comprensorio Alta Val Nure

Questo repository **pubblico** contiene solo la procedura che costruisce le **mappe di base offline** usate dall'app TrailValley e i pacchetti pronti, pubblicati come *release*. Il codice dell'app e i dati dell'associazione (sentieri, pali, segnalazioni) sono in un repository privato separato.

## Pacchetti
| Area | File |
|---|---|
| Intero comprensorio | `base_comprensorio.pmtiles`, `curve_comprensorio.pmtiles` |
| Bettola, Farini, Ferriere, Ponte dell'Olio | `base_<comune>.pmtiles`, `curve_<comune>.pmtiles` |
| Solo dashboard web (~30 km attorno al comprensorio, zoom 14) | `base_dashboard.pmtiles` |

Elenco aggiornato con dimensioni e impronte SHA-256: [`manifest.json` dell'ultima release](https://github.com/samuelebortolotto/trailvalley-mappe/releases/latest/download/manifest.json).

I pacchetti si rigenerano automaticamente il **2 di ogni mese** (GitHub Actions, `.github/workflows/costruisci-mappe.yml`).

## Come sono fatti
- **Mappa di base**: tile vettoriali estratti da una build giornaliera di OpenStreetMap di [Protomaps](https://protomaps.com), formato [PMTiles](https://docs.protomaps.com/pmtiles/), fino allo zoom 15.
- **Curve di livello**: ogni 25 m, con direttrici ogni 100 m, calcolate con GDAL dal modello digitale del terreno **TINITALY 1.1** (INGV, 10 m) e trasformate in tile vettoriali con tippecanoe.
- **Aree**: riquadro del comune (confini ISTAT 2026 via openpolis, CC BY 4.0) con circa 2 km di margine.

## Licenze e attribuzioni
- Dati cartografici © **OpenStreetMap contributors**, licenza [ODbL](https://www.openstreetmap.org/copyright).
- Schema dei tile: **Protomaps** basemaps.
- Curve di livello derivate da **TINITALY/01** – Tarquini S. et al., INGV, [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/), doi:10.13127/tinitaly/1.1.
- Confini comunali: **ISTAT**, tramite openpolis/geojson-italy, CC BY 4.0.
- Script di questo repository: licenza MIT.
