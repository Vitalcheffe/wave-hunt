# WAVE HUNT — Direction Artistique & Moodboard

## Principes (non négociables)

1. **Naturel et lumineux, jamais néon-sur-noir.** Le monde est un couloir de biomes
   en plein jour : herbe, savane dorée, jungle profonde, dunes, neige, marais d'émeraude.
   Le violet/néon est interdit.
2. **Lisible comme un vrai jeu.** Couleurs plates et saturées avec parcimonie,
   silhouettes chunky low-poly, lucarnes d'interface charbon chaud + laiton doré.
3. **Professionnel, pas enfantin.** Typographie GothamBlack pour les titres,
   Gotham pour le corps. Aucun emoji, aucun arc-en-ciel gratuit, aucun dégradé criard.
4. **100% procédural** : `Instance.new` uniquement — pas de mesh, pas de texture
   importée, pas d'image externé. Les références ci-dessous servent le *feel*,
   pas l'asset.

## Palette (Config.Theme)

| Rôle | Couleur | Usage |
| --- | --- | --- |
| Hunt green | `#2F6A46` | primaire, panneaux actifs, portée |
| Deep green | `#1F4E37` | fonds secondaires |
| Brass gold | `#FFC72C` | accents, cash, hiérarchies |
| Wave warning | `#FFAA28` | annonces de vague |
| Danger | `#C94A38` | erreurs, ventes, vague active |
| UI charcoal | `#1C1F22` | panneaux (sur monde lumineux) |

Biomes : Prairie `#6DA84F` · Savane `#D8B26A` · Jungle `#347842` ·
Désert `#DEB887` · Toundra `#DEECF2` · Marais `#496256` — brouillards assortis,
fog client lerp par zone.

## Moodboard (références web réelles, OSS-stable)

Environnements :
- Prairie low-poly lumineuse : https://z-cdn.chatglm.cn/image-search-mcp/images-ppt/a25ba6d2382c.jpg
- Savane stylisée / acacias : https://z-cdn.chatglm.cn/image-search-mcp/images-ppt/e0870a4fd38d.png
- Savane chaude : https://z-cdn.chatglm.cn/image-search-mcp/images-ppt/8fca469d6ea9.jpg
- Jungle luxuriante : https://z-cdn.chatglm.cn/image-search-mcp/images-ppt/6bf0cbee02d3.jpg
- Prairie détaillée (variété de props) : https://z-cdn.chatglm.cn/image-search-mcp/images-ppt/82b63e14862e.jpg

Créatures & silhouettes :
- Set d'animaux low-poly : https://z-cdn.chatglm.cn/image-search-mcp/images-ppt/1b0babd67d40.jpg
- Renard low-poly (silhouette quad) : https://z-cdn.chatglm.cn/image-search-mcp/images-ppt/d065286c1dd2.jpg

UI :
- HUD / scope propre : https://z-cdn.chatglm.cn/image-search-mcp/images-ppt/714933da9538.jpg
- Overlay minimal : https://z-cdn.chatglm.cn/image-search-mcp/images-ppt/4a93a1fd527b.jpg

## Le moment signature

La **vague** : mur translucide bleu océan avec crête d'écume, klaxon 10 s avant,
tremblement du bandeau HUD, lampes ambrées des refuges qui balisent la fuite.
Puis les **dés** : faces qui défilent au centre de l'écran et le burst
`LUCK x128` en GothamBlack doré — la machine à sous du tir.

## Anti-exemples (ce qu'on ne fait PAS)

- Fond noir + traits néon sur tout.
- Cube voxel sans identité / texture bruitée gratuite.
- UI « gamin » : Comic Sans, partout coloré, boutons confettis.
- Mash-up spatial (le jeu est un safari terrestre).
