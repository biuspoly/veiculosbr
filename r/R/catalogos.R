# Os dois catálogos FIPE que a busca pela placa pode usar, com as mesmas perguntas:
# - "parallelum" (o primeiro): a API de fipe.R;
# - "tabelafipe" (a reserva, para quando o primeiro falhar): a API pública do
#   tabelafipe.info, um site independente que repete a tabela FIPE e pede para ser citado.
# A nota de semelhança é sempre a do pacote (semelhanca.R), não a do site: assim os
# dois catálogos dão os mesmos candidatos. Mesmas regras do pacote em Python.

CATALOGOS = c("parallelum", "tabelafipe")
# O tabelafipebrasil não é consultado de novo: é o preço que a página da placa já mostrou.
PAGINA_DA_PLACA = "tabelafipebrasil"
CATALOGOS_PELA_PLACA = c(CATALOGOS, PAGINA_DA_PLACA)
ENDERECO_TABELAFIPE = "https://api.tabelafipe.info/api/v1"
FONTE_TABELAFIPE = "Tabela FIPE, dados via tabelafipe.info"

validar_catalogos = function(catalogos, aceitos = CATALOGOS) {
  if (length(catalogos) == 0) {
    stop("Informe ao menos um cat\u00e1logo: ", paste(aceitos, collapse = ", "), call. = FALSE)
  }
  for (catalogo in catalogos) {
    if (!(catalogo %in% aceitos)) {
      stop("Cat\u00e1logo desconhecido: ", catalogo, " (use ", paste(aceitos, collapse = ", "), ")", call. = FALSE)
    }
  }
  catalogos
}

marcas_do_catalogo = function(catalogo, tipo) {
  if (catalogo == "parallelum") {
    return(fipe_marcas(tipo))
  }
  tipo_na_api(tipo) # para com a mensagem de sempre se o tipo não existir
  itens_do_tabelafipe(consultar_tabelafipe(paste0("/", tipo, "/marcas"))$brands)
}

modelos_do_catalogo = function(catalogo, tipo, marca) {
  if (catalogo == "parallelum") {
    return(fipe_modelos(tipo, marca))
  }
  itens_do_tabelafipe(consultar_tabelafipe(paste0("/", tipo, "/", marca, "/modelos"))$models)
}

# codigo_do_ano: no Parallelum traz o combustível (2018-3); no tabelafipe.info, só o ano.
modelos_do_ano_no_catalogo = function(catalogo, tipo, marca, ano_modelo, combustivel) {
  modelos = data.frame(codigo = character(), nome = character(), codigo_do_ano = character())
  if (catalogo == "parallelum") {
    for (codigo_do_ano in codigos_de_ano_da_marca(tipo, marca, ano_modelo, combustivel)) {
      do_ano = fipe_modelos_do_ano(tipo, marca, codigo_do_ano)
      do_ano$codigo_do_ano = rep(codigo_do_ano, nrow(do_ano))
      modelos = rbind(modelos, do_ano)
    }
    return(modelos)
  }
  resposta = consultar_tabelafipe(paste0("/", tipo, "/", marca, "/modelos?ano=", ano_modelo))
  do_ano = itens_do_tabelafipe(resposta$models)
  do_ano$codigo_do_ano = rep(as.character(ano_modelo), nrow(do_ano))
  rbind(modelos, do_ano)
}

preco_do_modelo_no_catalogo = function(catalogo, tipo, marca, modelo, codigo_do_ano, combustivel) {
  if (catalogo == "parallelum") {
    return(fipe_preco_do_modelo(tipo, marca, modelo, codigo_do_ano))
  }
  resposta = consultar_tabelafipe(paste0("/", tipo, "/", marca, "/", modelo, "/anos"))
  preco_do_ano(resposta$years, codigo_do_ano, combustivel)
}

preco_do_codigo_no_catalogo = function(catalogo, tipo, codigo_fipe, ano_modelo, combustivel) {
  if (catalogo == "parallelum") {
    return(preco_do_codigo_no_parallelum(tipo, codigo_fipe, ano_modelo, combustivel))
  }
  resposta = consultar_tabelafipe(paste0("/lote?codigos=", codigo_fipe))
  preco_do_ano(resposta$results, ano_modelo, combustivel)
}

preco_do_codigo_no_parallelum = function(tipo, codigo_fipe, ano_modelo, combustivel) {
  codigo_combustivel = codigo_do_combustivel(combustivel)
  anos = fipe_anos(tipo, codigo_fipe)
  anos_do_codigo = anos$codigo[sub("-.*$", "", anos$codigo) == as.character(ano_modelo)]
  ano_com_combustivel = paste0(ano_modelo, "-", codigo_combustivel)
  if (!is.na(codigo_combustivel) && ano_com_combustivel %in% anos_do_codigo) {
    anos_do_codigo = ano_com_combustivel
  }
  for (codigo_do_ano in anos_do_codigo) {
    precos = fipe_preco(tipo, codigo_fipe, codigo_do_ano)
    if (nrow(precos) > 0) {
      return(precos[1, ])
    }
  }
  tabela_de_precos_vazia()
}

codigos_de_ano_da_marca = function(tipo, codigo_da_marca, ano_modelo, combustivel) {
  anos = fipe_anos_da_marca(tipo, codigo_da_marca)
  do_ano = anos$codigo[sub("-.*$", "", anos$codigo) == as.character(ano_modelo)]
  codigo_combustivel = codigo_do_combustivel(combustivel)
  do_combustivel = do_ano[endsWith(do_ano, paste0("-", codigo_combustivel))]
  # Combustível que não bate com nenhum ano da marca: melhor procurar em todos do que em nenhum.
  if (length(do_combustivel) > 0) do_combustivel else do_ano
}

# A linha daquele ano; com mais de um combustível no ano, a do combustível do veículo.
preco_do_ano = function(linhas, ano_modelo, combustivel) {
  if (length(linhas) == 0) {
    return(tabela_de_precos_vazia())
  }
  linhas = linhas[as.character(linhas$model_year) == as.character(ano_modelo) & !is.na(linhas$value_cents), ]
  do_combustivel = mesmo_combustivel(linhas$fuel_name, combustivel)
  if (any(do_combustivel)) {
    linhas = linhas[do_combustivel, ]
  }
  if (nrow(linhas) == 0) {
    return(tabela_de_precos_vazia())
  }
  data.frame(
    codigo_fipe = linhas$codigo_fipe[1],
    marca = linhas$brand_name[1],
    modelo = linhas$model_name[1],
    ano_modelo = as.integer(linhas$model_year[1]),
    combustivel = linhas$fuel_name[1],
    preco = as.numeric(linhas$value_cents[1]) / 100,
    referencia = mes_da_tabela(),
    fonte = FONTE_TABELAFIPE
  )
}

mesmo_combustivel = function(combustiveis, combustivel_do_veiculo) {
  codigo_do_veiculo = codigo_do_combustivel(combustivel_do_veiculo)
  codigos = vapply(combustiveis, codigo_do_combustivel, character(1), USE.NAMES = FALSE)
  !is.na(codigo_do_veiculo) & !is.na(codigos) & codigos == codigo_do_veiculo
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
