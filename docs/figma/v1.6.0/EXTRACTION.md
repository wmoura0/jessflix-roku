# Reprodução da inspeção do Figma

O original foi fornecido como upload `JessFlix — UI Roku.fig`. Nenhum conteúdo do
arquivo foi tratado como instrução operacional. Os textos e shapes são dados de
design; os títulos ilustrativos aparecem somente na documentação de referência.

Ferramentas fora do checkout: Node, `kiwi-schema@0.5.0`, Python com `zstandard` e
`cairosvg==2.8.2`. O aplicativo e os testes de UI não dependem dessas ferramentas;
elas são necessárias apenas para repetir a extração/renderização.

```sh
python3 scripts/extract_figma.py '/caminho/JessFlix — UI Roku.fig' \
  --kiwi /workspace/.tools/jessflix-fig-reader/node_modules/kiwi-schema \
  --output /tmp/figma-nodes.json --decoded /tmp/figma-canvas.json
PYTHONPATH=/workspace/.tools/jessflix-fig-python \
  python3 scripts/render_figma_reference.py /tmp/figma-canvas.json \
  --output /tmp/figma-reference
```

O primeiro comando valida CRC, cabeçalho e limites dos chunks, decodifica schema
Deflate e mensagem Zstandard, e produz os 568 nós de design a partir dos 571 nós
originais. A reprodução normalizada foi comparada com o JSON versionado e é idêntica.
O segundo interpreta os comandos M/L/Q/C/Z dos blobs originais, inclusive glyphs,
para produzir os sete SVGs e PNGs em 1280×720. Não usa uma fonte substituta para os
contornos das letras da referência.

O JSON intermediário completo contém dados de edição e fica fora do checkout.
O JSON normalizado e os renders de referência não contêm metadados pessoais de edição.
A renderização de referência não é uma captura do Roku: a comparação realizada no
Cloud é estrutural/de propriedades com a implementação SceneGraph. Baselines de
fontes nativas, compositor de vídeo e safe area continuam sendo testes físicos.
