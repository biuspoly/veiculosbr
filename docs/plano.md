# Plano do veiculosbr

Situação em 26/10/2026: **versão 0.1.0 pronta nas duas linguagens.** Enxugada no mesmo dia, a pedido do
usuário: sem chassi, sem conferência de `robots.txt`, sem cache em disco ("é consulta, não quero salvar
nada") e só 13 funções públicas. O R passa no `R CMD check --as-cran`
sem erro, aviso ou nota; o Python passa no pytest e no ruff. Os dois conferem os mesmos casos de `casos/`.

Publicação (29/10/2026): o repositório ficou público (o histórico foi reescrito antes, para tirar uma placa
real de uma mensagem de commit e o que o `origem.md` contava do projeto da empresa) e a versão 0.1.1 foi
enviada ao CRAN (falta a confirmação do mantenedor por e-mail e a revisão). A 0.1.1 só existe porque a
0.1.0, enviada antes com o nome e o e-mail do mantenedor errados, foi confirmada por engano e ocupou a fila. O PyPI espera as contas e os
tokens do usuário: primeiro o TestPyPI, depois o PyPI.

## O que já existia antes

| Peça | Python | R |
|---|---|---|
| Placa: validar, formatar, converter para Mercosul | `brutils` (MIT) | nada |
| RENAVAM | `brutils` (`is_valid_renavam`) | nada |
| Tabela FIPE | `pyfipe` (lê o site da FIPE, devolve pandas); `python-fipe` arquivado em 2018 | `fipe` (Italo Cegatta) saiu do CRAN em 24/04/2022 |
| FIPE pela placa | nada | nada |

O que o veiculosbr faz a mais que o `brutils`: converte a placa nos dois sentidos, diz o estado de origem pela
faixa de letras e tem o FIPE pela placa com todos os candidatos.
O RENAVAM foi conferido contra o `brutils` em 20.000 números aleatórios, sem nenhuma diferença.

## O que o pacote faz (as 14 funções públicas)

1. **Placa**: `placa_valida`, `placa_tipo`, `placa_para_mercosul`, `placa_para_antiga`, `placa_formatar`,
   `placa_uf`.
2. **RENAVAM**: `renavam_valido` (aceita o antigo, de 9 dígitos).
3. **FIPE pelo catálogo**: `fipe_marcas`, `fipe_modelos`, `fipe_anos`, `fipe_preco`, pela API v2 do Parallelum,
   e `fipe_precos_da_marca` (29/10/2026, a pedido do usuário): `fipe_modelos` devolve o código do modelo,
   não o FIPE, e não havia caminho público do modelo ao preço. Uma consulta por modelo; a tabela inteira
   (dezenas de milhares de consultas, para 500 por dia sem token e 1.000 com ele) continua fora.
   Desde 18/12/2026 (usuário: "pode considerar como fonte se ele trouxer os dados também"), as cinco aceitam
   `fonte = "tabelafipe"`. Uma fonte por vez, sem troca automática: o código da marca e do modelo é de cada
   site ("80" e "honda"). O `catalogo_preco` nelas foi recusado pelo usuário ("não faz sentido").
4. **FIPE pela placa**: `fipe_por_placa` (a cascata) e `fipe_candidatos` (a busca por nome parecido):
   - os códigos que a fonte da placa mostra são conferidos no catálogo, no ano-modelo do veículo;
   - sem código na fonte, entram todos os modelos da marca naquele ano a até 0,15 da nota do melhor (piso
     0,3). Uma nota mínima fixa não servia: o cadastro escreve "15.190 CRM 4X2 4P" e a FIPE "15-190 E
     Worker 2p", e o certo fica com 0,36;
   - sem ano-modelo, procura nos dois anos possíveis; sem tipo de veículo, escolhe pelo catálogo;
   - reboque e o que mais a FIPE não cobre voltam sem candidato e com o aviso.

Conferido em 26/10/2026 com quatro placas reais (que não entram no repositório): só pelo catálogo, o pacote
achou os mesmos códigos e preços que o tabelafipebrasil mostrava.

## Fontes de placa

| Fonte | Robôs | Como responde | Decisão |
|---|---|---|---|
| tabelafipebrasil.com, `/placa/{placa}` | permitidos | HTML simples; **limita as consultas por IP** (429 do Cloudflare depois de pouco mais de uma dezena numa tarde, por mais de uma hora) | **fonte padrão**, devagar e com cache |
| Parallelum, `/api/v2/plates/{placa}` | API pública | JSON; 5 consultas/**mês** sem token, 10 com o token gratuito | **só quando pedida**; o pacote avisa quantas sobraram |
| placafipe.com.br | permitidos | aplicativo que só monta a página com JavaScript | **fora por enquanto**: o chromote não abriu o navegador nesta máquina (sem Chrome; o Edge sem tela não subiu), e código não testado não entra |
| placafipe.com | bloqueia `/placa/` para robôs de IA; Cloudflare 403 | — | fora |
| keplaca.com | o mesmo `robots.txt` do placafipe.com; desafio do Cloudflare | — | fora |
| consultarplaca.com.br | — | pago por crédito | fora |
| carrofipe.com.br (18/12/2026) | bloqueia `/api` | não há página de resultado: o formulário chama a API interna do site, e o relatório completo é pago por Pix | fora (seria usar API escondida) |
| buscafipe.com (18/12/2026) | bloqueia `/api/` | `/consulta-placa/?placa=` devolve só a página genérica; o veículo vem da API interna | fora, pelo mesmo motivo |

O tabelafipebrasil e o Parallelum devolveram o mesmo veículo (mesmo final de chassi): leem a mesma base.

Desde 18/12/2026 (pedido do usuário: "tudo o que conseguir coletar informando placa"), a ficha da página também
dá `especie`, `cilindrada`, `passageiros`, `peso_bruto_total` e `importado`; antes esses rótulos eram lidos
só para não confundir campo vazio com o rótulo seguinte. O peso fica como texto: o site não diz a unidade (uma
moto aparece com "29").

Também desde 18/12/2026 (usuário: "sim", sobre ler o IPVA), `fipe_por_placa` devolve `ipva`: a tabela "O mesmo
IPVA nos outros estados" da página (23 estados em dezembro de 2026, separados por ano: "IPVA 2027", "IPVA
2026"), com valor venal, alíquota e imposto, e `estado_da_placa` marcando o do registro. É lida pelo nome do
estado depois do título "IPVA <ano>". O bloco "IPVA desta moto", que vem antes, **não** é lido: na placa de
Alagoas ele diz que não há detalhes, e falta ver como ele vem numa placa de estado coberto (a tabela já traz
o mesmo número). O IPVA não depende da placa, e sim de modelo, ano e estado; o pacote avisa que é estimativa
(sem isenção nem desconto).

Regras de toda fonte lida: o robô se identifica, espera entre consultas ao mesmo site (3 s no tabelafipebrasil;
1,5 s no Parallelum, que em 29/10/2026 respondia `x-throttle-limit: 50` por minuto) e fica 10 minutos
sem consultar um site que respondeu 429 ou 403. Nada vai para o disco; a mesma consulta na mesma sessão sai
da memória. O recurso do `pydoll` de passar pelo Cloudflare **não** é usado: um site com desafio
está dizendo que não quer robô.

### Como a página de placa é lida (15/12/2026)

O site mudou a marcação (rótulo de `<td>` para `<th>`, preço de tabela para lista, "Segmento" virou "Tipo
Veiculo") e o pacote passou a responder "placa não encontrada" para placa que existia. Por isso a leitura
deixou de usar tag e classe (`pagina_de_placa.py` e `pagina_de_placa.R`):

- a ficha é a maior sequência de rótulo conhecido e valor; nome novo entra em `ROTULOS_DO_CAMPO`;
- o preço é o `R$` logo depois de um código no formato `000000-0`;
- sem ficha, vale a frase "Placa ... corresponde a moto Honda ...", com aviso;
- placa inexistente responde HTTP 404 (conferido com uma placa ZZ). Página que abre e não dá para ler é falha
  de leitura, nunca "não encontrada".

Os tipos além de "Motocicleta" vêm do cadastro do Senatran e ainda não foram vistos na página nova.

No mesmo dia: o catálogo separa Flex (código 5), e o pacote procurava flex como Gasolina (1) e
"Alcool / Gasolina" como Álcool (2). Corrigido.

### Tração e segundo catálogo (15/12/2026)

- O cadastro gruda a tração nas letras ("FH 540 6X4T", "R 450 A6X2", "HILUX CD4X4"), e a busca por nome não a
  reconhecia: as versões empatavam e a 4x2 vinha primeiro (no FH 540 2021, R$ 525.850 em vez dos R$ 587.341 da
  6x4). `palavras_do_nome` agora separa a tração.
- Catálogo novo, **a reserva do Parallelum** (`catalogo_preco`, em `fipe_por_placa` e `fipe_candidatos`): a
  API do tabelafipe.info. Sem cadastro, 60 consultas por minuto, uso livre com citação. Não diz quem mantém, por
  isso é o segundo. Usa a nota de semelhança do pacote, não a do site. Conferido ao vivo com 7 veículos: os
  mesmos códigos, preços e mês do Parallelum.
- O nome `catalogo_preco` e a reserva automática são pedido do usuário (`fontes` e `catalogos` confundiam). Se
  nenhum catálogo responder, fica o preço que a página da placa mostrou; antes, ele se perdia. O
  tabelafipebrasil também entra em `catalogo_preco` (usuário: "catalogo pode ser os tres tambem, ja que traz
  preço"): é o preço da página, sem consulta nova.
- O `robots.txt` de `api.tabelafipe.info` libera a API; o de `tabelafipe.info` fecha `/api/` só naquele endereço.
- Outros sites de placa vistos no mesmo dia, sem consultar placa nenhuma: carrofipe.com.br e buscafipe.com não
  mostram captcha e deixam ler as páginas (falta testar); fipeplaca.com.br e consultadeplaca.net têm captcha, e
  placamaster.com respondeu 403: fora.

## Dependências

| | R | Python |
|---|---|---|
| Placa e RENAVAM | R base | biblioteca padrão |
| Rede | `httr2`, `jsonlite` | `httpx` |
| Página de placa | `rvest` | `selectolax` (leitor `lexbor`; o antigo saiu na 1.0) |
| Testes | `testthat`, `withr` | `pytest` |

A semelhança usa a mesma conta nas duas linguagens (Levenshtein: `adist` no R, escrita à mão no Python), sem
`stringdist` nem `rapidfuzz`. Os testes não usam `httptest2` nem `respx`, como estava no plano: as duas
linguagens leem as respostas gravadas da mesma pasta (`VEICULOSBR_RESPOSTAS_GRAVADAS`), com o mesmo nome de
arquivo, o que dispensa uma dependência de cada lado. `chromote` e `pydoll` ficaram de fora com a fonte do
placafipe.com.br.

## Próximos passos

1. Terminar a publicação: a revisão do CRAN (responder o que o revisor pedir) e o PyPI; depois, o r-universe.
2. Uma página de demonstração no site de portfólio (`biuspoly/portfolio`).
3. Testar o placafipe.com.br numa máquina com o Chrome instalado; se funcionar, entra como fonte opcional.
4. Refazer `dados/` quando o Senatran distribuir faixas novas (a tabela é a de janeiro de 2025).

## O que saiu, e por quê

- **Chassi** (país, fabricante, ano-modelo, dígito 9): o usuário não quis. As duas tabelas da Wikipédia saíram
  junto.
- **Conferência do `robots.txt`**: o usuário achou desnecessária. A escolha das fontes continua: site que se
  protege com desafio anti-robô não é usado.
- **Cache em disco** (7 dias o catálogo, 30 a placa): "é consulta, não quero salvar nada". Ficou só a memória
  da sessão, que evita repetir a mesma consulta dentro de uma busca (a lista de marcas é pedida várias vezes).
- **Funções que só serviam de peça** (limpar placa e RENAVAM, dígito do RENAVAM, valor em reais, os endpoints
  miúdos do catálogo, a nota de semelhança e `placa_consultar`) continuam por dentro, fora da lista pública.
