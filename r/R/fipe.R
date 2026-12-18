# Tabela FIPE pelo catálogo: marca, modelo, ano e preço, de uma de duas fontes
# (descritas em ?fipe). Mesmas regras do pacote em Python.

ENDERECO_DA_API = "https://fipe.parallelum.com.br/api/v2"
FONTE_DO_CATALOGO = "Tabela FIPE, pela API do Parallelum (fipe.parallelum.com.br)"
TIPO_NA_API = c(carros = "cars", motos = "motorcycles", caminhoes = "trucks")
CODIGO_DO_COMBUSTIVEL = c(GASOLINA = "1", ALCOOL = "2", ETANOL = "2", DIESEL = "3", FLEX = "5")
FONTES_DO_CATALOGO = c("parallelum", "tabelafipe")
ENDERECO_TABELAFIPE = "https://api.tabelafipe.info/api/v1"
FONTE_TABELAFIPE = "Tabela FIPE, dados via tabelafipe.info"
# O número do combustível no código do ano do Parallelum (2018-3 é 2018 a diesel).
# O tabelafipe.info escreve só o nome, e o pacote monta o mesmo código.
COMBUSTIVEL_NO_CODIGO_DO_ANO = c(GASOLINA = "1", ALCOOL = "2", DIESEL = "3", ELETRICO = "4", FLEX = "5", HIBRIDO = "6")

#' Tabela FIPE pelo catálogo
#'
#' Consultas à tabela da Fundação Instituto de Pesquisas Econômicas (FIPE),
#' de uma de duas fontes (`fonte`):
#' - `"parallelum"` (padrão): a API pública do Parallelum. Sem token, são 500
#'   consultas por dia; com o token gratuito de <https://fipe.api.br> na
#'   variável de ambiente `VEICULOSBR_FIPE_TOKEN`, 1.000. Aceita até 50
#'   consultas por minuto.
#' - `"tabelafipe"`: a API pública do tabelafipe.info, um site independente
#'   que repete a tabela FIPE. Sem cadastro, 60 consultas por minuto.
#'
#' Entre duas consultas ao mesmo site, o pacote espera 1,5 segundo. Nada é
#' gravado em disco; a mesma consulta feita de novo na mesma sessão não volta à
#' internet.
#'
#' **Uma fonte por vez, sem trocar sozinho:** o código da marca e o do modelo
#' mudam de uma para a outra (a Honda é `"80"` no Parallelum e `"honda"` no
#' tabelafipe.info), então use a mesma `fonte` do `fipe_marcas()` em diante. O
#' código FIPE e o código do ano (`2018-3`) são os mesmos nas duas.
#'
#' - `fipe_marcas()`: as marcas de um tipo de veículo.
#' - `fipe_modelos()`: os modelos de uma marca. O `codigo` é o do modelo no
#'   catálogo, não o código FIPE: o preço de todos sai de `fipe_precos_da_marca()`.
#' - `fipe_anos()`: os anos (com o combustível, ex. `2018-3`) de um código FIPE.
#' - `fipe_preco()`: o preço de um código FIPE num ano. `ano = 2018` traz todos
#'   os combustíveis daquele ano; `ano = "2018-3"` só aquele. O ano 32000 é a
#'   convenção da FIPE para o veículo zero quilômetro.
#' - `fipe_precos_da_marca()`: o preço de todos os modelos de uma marca num ano,
#'   com o código FIPE de cada um (o `ano` como em `fipe_preco()`). Faz uma
#'   consulta por modelo, mais uma ou duas: uma marca grande leva mais de um
#'   minuto e gasta uma boa parte da cota do dia.
#'
#' @param tipo `"carros"`, `"motos"` ou `"caminhoes"`.
#' @param marca O código da marca (coluna `codigo` de `fipe_marcas()`).
#' @param codigo_fipe O código FIPE, como `"515134-1"`.
#' @param ano Ano-modelo (`2018`) ou o código do ano com combustível (`"2018-3"`).
#' @param fonte De onde vem a tabela: `"parallelum"` (padrão) ou `"tabelafipe"`.
#' @return Um `data.frame`. Os de preço têm `codigo_fipe`, `marca`, `modelo`,
#'   `ano_modelo`, `combustivel`, `preco` (em reais), `referencia` (o mês da
#'   tabela) e `fonte`.
#' @source A API pública do Parallelum (<https://fipe.parallelum.com.br>,
#'   documentação em <https://fipe.api.br/docs/api>) e a do tabelafipe.info
#'   (<https://tabelafipe.info/api-tabela-fipe>), que repetem a tabela de
#'   <https://veiculos.fipe.org.br>.
#' @examples
#' \dontrun{
#' # Vão à internet
#' marcas = fipe_marcas("caminhoes")
#' fipe_preco("caminhoes", "515134-1", 2018)
#' fipe_precos_da_marca("motos", "80", 2005)
#' fipe_precos_da_marca("motos", "honda", 2005, fonte = "tabelafipe")
#' }
#' @name fipe
NULL

fipe_referencias = function() {
  lista = consultar_catalogo("/references")
  if (length(lista) == 0) {
    return(data.frame(codigo = character(), mes = character()))
  }
  data.frame(codigo = as.character(lista$code), mes = lista$month)
}

#' @rdname fipe
#' @export
fipe_marcas = function(tipo, fonte = "parallelum") {
  if (validar_fonte(fonte) == "tabelafipe") {
    tipo_na_api(tipo) # para com a mensagem de sempre se o tipo não existir
    return(itens_do_tabelafipe(consultar_tabelafipe(paste0("/", tipo, "/marcas"))$brands))
  }
  itens_do_catalogo(consultar_catalogo(paste0("/", tipo_na_api(tipo), "/brands")))
}

#' @rdname fipe
#' @export
fipe_modelos = function(tipo, marca, fonte = "parallelum") {
  if (validar_fonte(fonte) == "tabelafipe") {
    tipo_na_api(tipo)
    return(itens_do_tabelafipe(consultar_tabelafipe(paste0("/", tipo, "/", marca, "/modelos"))$models))
  }
  itens_do_catalogo(consultar_catalogo(paste0("/", tipo_na_api(tipo), "/brands/", marca, "/models")))
}

fipe_anos_da_marca = function(tipo, marca) {
  itens_do_catalogo(consultar_catalogo(paste0("/", tipo_na_api(tipo), "/brands/", marca, "/years")))
}

fipe_modelos_do_ano = function(tipo, marca, ano) {
  caminho = paste0("/", tipo_na_api(tipo), "/brands/", marca, "/years/", ano, "/models")
  itens_do_catalogo(consultar_catalogo(caminho))
}

#' @rdname fipe
#' @export
fipe_anos = function(tipo, codigo_fipe, fonte = "parallelum") {
  if (validar_fonte(fonte) == "tabelafipe") {
    linhas = linhas_do_codigo_no_tabelafipe(tipo, codigo_fipe)
    if (nrow(linhas) == 0) {
      return(data.frame(codigo = character(), nome = character()))
    }
    codigos = codigo_do_ano_da_linha(linhas$model_year, linhas$fuel_name)
    nomes = paste(linhas$model_year, linhas$fuel_name)
    primeira_vez = !duplicated(codigos)
    return(data.frame(codigo = codigos[primeira_vez], nome = nomes[primeira_vez]))
  }
  itens_do_catalogo(consultar_catalogo(paste0("/", tipo_na_api(tipo), "/", codigo_fipe, "/years")))
}

#' @rdname fipe
#' @export
fipe_preco = function(tipo, codigo_fipe, ano, fonte = "parallelum") {
  if (validar_fonte(fonte) == "tabelafipe") {
    return(precos_das_linhas(linhas_do_ano(linhas_do_codigo_no_tabelafipe(tipo, codigo_fipe), ano)))
  }
  codigos_do_ano = filtrar_codigos_do_ano(fipe_anos(tipo, codigo_fipe), ano)
  precos = lapply(codigos_do_ano, function(codigo_do_ano) {
    detalhe = consultar_catalogo(paste0("/", tipo_na_api(tipo), "/", codigo_fipe, "/years/", codigo_do_ano))
    preco_do_detalhe(detalhe)
  })
  juntar_precos(precos)
}

#' @rdname fipe
#' @export
fipe_precos_da_marca = function(tipo, marca, ano, fonte = "parallelum") {
  if (validar_fonte(fonte) == "tabelafipe") {
    tipo_na_api(tipo)
    so_o_ano = sub("-.*$", "", as.character(ano))
    caminho = paste0("/", tipo, "/", marca, "/modelos?ano=", so_o_ano)
    modelos = itens_do_tabelafipe(consultar_tabelafipe(caminho)$models)
    precos = list()
    for (modelo in modelos$codigo) {
      linhas = consultar_tabelafipe(paste0("/", tipo, "/", marca, "/", modelo, "/anos"))$years
      precos[[length(precos) + 1]] = precos_das_linhas(linhas_do_ano(linhas, ano))
    }
    return(juntar_precos(precos))
  }
  precos = list()
  for (codigo_do_ano in filtrar_codigos_do_ano(fipe_anos_da_marca(tipo, marca), ano)) {
    modelos = fipe_modelos_do_ano(tipo, marca, codigo_do_ano)
    for (modelo in modelos$codigo) {
      precos[[length(precos) + 1]] = fipe_preco_do_modelo(tipo, marca, modelo, codigo_do_ano)
    }
  }
  juntar_precos(precos)
}

# ano = 2018 fica com todos os combustíveis daquele ano; "2018-3", só com aquele.
filtrar_codigos_do_ano = function(anos, ano) {
  if (is.character(ano) && grepl("-", ano, fixed = TRUE)) {
    codigos = anos$codigo[anos$codigo == ano]
  } else {
    codigos = anos$codigo[sub("-.*$", "", anos$codigo) == as.character(ano)]
  }
  codigos
}

# O preço pelo código do modelo (não o código FIPE), como a busca de candidatos acha.
fipe_preco_do_modelo = function(tipo, marca, modelo, ano) {
  caminho = paste0("/", tipo_na_api(tipo), "/brands/", marca, "/models/", modelo, "/years/", ano)
  juntar_precos(list(preco_do_detalhe(consultar_catalogo(caminho))))
}

# "R$ 257.276,00" -> 257276
valor_em_reais = function(texto) {
  texto = ifelse(is.na(texto), "", as.character(texto))
  numeros = gsub("[^0-9,]", "", texto)
  valor = suppressWarnings(as.numeric(sub(",", ".", numeros, fixed = TRUE)))
  valor[numeros == ""] = NA_real_
  valor
}

codigo_do_combustivel = function(combustivel) {
  palavras = intersect(palavras_do_nome(combustivel), names(CODIGO_DO_COMBUSTIVEL))
  codigos = unname(CODIGO_DO_COMBUSTIVEL[palavras])
  if (all(c("1", "2") %in% codigos)) {
    return(unname(CODIGO_DO_COMBUSTIVEL["FLEX"])) # o cadastro da placa escreve "Alcool / Gasolina"
  }
  if (length(codigos) == 0) NA_character_ else max(codigos)
}

tabela_de_precos_vazia = function() {
  data.frame(
    codigo_fipe = character(), marca = character(), modelo = character(), ano_modelo = integer(),
    combustivel = character(), preco = numeric(), referencia = character(), fonte = character()
  )
}

preco_do_detalhe = function(detalhe) {
  if (length(detalhe) == 0 || is.null(detalhe$codeFipe)) {
    return(NULL)
  }
  data.frame(
    codigo_fipe = detalhe$codeFipe,
    marca = detalhe$brand,
    modelo = detalhe$model,
    ano_modelo = as.integer(detalhe$modelYear),
    combustivel = detalhe$fuel,
    preco = valor_em_reais(detalhe$price),
    referencia = detalhe$referenceMonth,
    fonte = FONTE_DO_CATALOGO
  )
}

juntar_precos = function(precos) {
  precos = Filter(Negate(is.null), precos)
  if (length(precos) == 0) {
    return(tabela_de_precos_vazia())
  }
  do.call(rbind, precos)
}

itens_do_catalogo = function(lista) {
  if (length(lista) == 0) {
    return(data.frame(codigo = character(), nome = character()))
  }
  data.frame(codigo = as.character(lista$code), nome = as.character(lista$name))
}

tipo_na_api = function(tipo) {
  if (length(tipo) != 1 || !(tipo %in% names(TIPO_NA_API))) {
    stop("tipo deve ser um destes: ", paste(names(TIPO_NA_API), collapse = ", "), " (veio ", tipo, ")", call. = FALSE)
  }
  unname(TIPO_NA_API[tipo])
}

validar_fonte = function(fonte) {
  if (length(fonte) != 1 || is.na(fonte) || !(fonte %in% FONTES_DO_CATALOGO)) {
    stop("fonte deve ser uma destas: ", paste(FONTES_DO_CATALOGO, collapse = ", "),
         " (veio ", paste(fonte, collapse = ", "), ")", call. = FALSE)
  }
  fonte
}

# 2018 a diesel vira "2018-3", como no Parallelum; combustível desconhecido fica só "2018".
codigo_do_ano_da_linha = function(anos, combustiveis) {
  codigos = character(length(anos))
  for (posicao in seq_along(anos)) {
    nome = paste(palavras_do_nome(combustiveis[posicao]), collapse = " ")
    if (nome %in% names(COMBUSTIVEL_NO_CODIGO_DO_ANO)) {
      codigos[posicao] = paste0(anos[posicao], "-", COMBUSTIVEL_NO_CODIGO_DO_ANO[[nome]])
    } else {
      codigos[posicao] = as.character(anos[posicao])
    }
  }
  codigos
}

# As linhas do tabelafipe.info daquele ano: 2018 fica com todos os combustíveis; "2018-3", só com aquele.
linhas_do_ano = function(linhas, ano) {
  if (length(linhas) == 0 || nrow(linhas) == 0) {
    return(NULL)
  }
  com_preco = linhas[!is.na(linhas$value_cents), , drop = FALSE]
  if (is.character(ano) && grepl("-", ano, fixed = TRUE)) {
    escolhidas = codigo_do_ano_da_linha(com_preco$model_year, com_preco$fuel_name) == ano
  } else {
    escolhidas = as.character(com_preco$model_year) == as.character(ano)
  }
  com_preco[escolhidas, , drop = FALSE]
}

precos_das_linhas = function(linhas) {
  if (length(linhas) == 0 || nrow(linhas) == 0) {
    return(tabela_de_precos_vazia())
  }
  data.frame(
    codigo_fipe = linhas$codigo_fipe,
    marca = linhas$brand_name,
    modelo = linhas$model_name,
    ano_modelo = as.integer(linhas$model_year),
    combustivel = linhas$fuel_name,
    preco = as.numeric(linhas$value_cents) / 100,
    referencia = rep(mes_da_tabela(), nrow(linhas)),
    fonte = rep(FONTE_TABELAFIPE, nrow(linhas))
  )
}

linhas_do_codigo_no_tabelafipe = function(tipo, codigo_fipe) {
  tipo_na_api(tipo)
  linhas = consultar_tabelafipe(paste0("/lote?codigos=", codigo_fipe))$results
  if (length(linhas) == 0 || is.null(linhas$url_path)) {
    return(data.frame())
  }
  # O lote não pede o tipo: fica só o do tipo pedido, como no Parallelum.
  do_tipo = !is.na(linhas$url_path) & startsWith(linhas$url_path, paste0("/", tipo, "/"))
  linhas[do_tipo, , drop = FALSE]
}

# O site escreve "dezembro/2026"; o Parallelum, "dezembro de 2026".
mes_da_tabela = function() {
  mes = consultar_tabelafipe("/referencia")$label
  if (is.null(mes)) NA_character_ else sub("/", " de ", mes, fixed = TRUE)
}

itens_do_tabelafipe = function(lista) {
  if (length(lista) == 0) {
    return(data.frame(codigo = character(), nome = character()))
  }
  data.frame(codigo = lista$slug, nome = lista$name)
}

consultar_tabelafipe = function(caminho) {
  resposta = baixar(paste0(ENDERECO_TABELAFIPE, caminho))
  # A API responde 404 quando a marca não tem nenhum modelo no ano pedido.
  if (resposta$status == 404L) {
    return(list())
  }
  jsonlite::fromJSON(resposta$texto, simplifyVector = TRUE)
}

consultar_catalogo = function(caminho) {
  token = Sys.getenv("VEICULOSBR_FIPE_TOKEN")
  cabecalhos = if (token != "") list("X-Subscription-Token" = token) else list()
  resposta = baixar(paste0(ENDERECO_DA_API, caminho), cabecalhos)
  if (resposta$status == 404L) {
    return(list())
  }
  jsonlite::fromJSON(resposta$texto, simplifyVector = TRUE)
}
