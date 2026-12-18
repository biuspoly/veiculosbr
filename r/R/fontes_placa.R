# De onde vêm os dados do veículo pela placa. Cada fonte é uma função à parte,
# com a mesma regra do pacote em Python (as fontes estão descritas em ?fipe_por_placa).

ENDERECO_TABELAFIPEBRASIL = "https://www.tabelafipebrasil.com/placa/"
ENDERECO_PARALLELUM_PLACA = "https://fipe.parallelum.com.br/api/v2/plates/"
FONTE_TABELAFIPEBRASIL = "tabelafipebrasil.com (p\u00e1gina p\u00fablica de placa)"
FONTE_PARALLELUM_PLACA = "Parallelum, busca por placa (fipe.parallelum.com.br)"
TEXTO_PLACA_NAO_ENCONTRADA = "placa n\u00e3o encontrada"
TEXTO_PAGINA_NAO_LIDA = "a p\u00e1gina abriu, mas o pacote n\u00e3o conseguiu ler o ve\u00edculo: o site pode ter mudado"
AVISO_FICHA_PELO_RESUMO = paste0(
  "A ficha do ve\u00edculo n\u00e3o foi achada na p\u00e1gina: marca, modelo e ano sa\u00edram da frase de ",
  "resumo, ent\u00e3o confira com mais cuidado."
)
CILINDRADA = "^([0-9]{1,2}\\.[0-9]{3}|[0-9]{2,5}) ?(?:CC|CM3|CM\u00b3)?$"
RESPOSTA_SIM_OU_NAO = c(SIM = TRUE, NAO = FALSE)
FONTES_DE_PLACA = c("tabelafipebrasil", "parallelum")

# Tenta as fontes na ordem e para na primeira que achar a placa. Devolve
# veiculo (NULL se nenhuma achou), fipe (os códigos que a fonte mostrou),
# ipva (o de cada estado, se a página mostrou), avisos e falhas. As fontes estão descritas em ?fipe_por_placa.
placa_consultar = function(placa, fontes = "tabelafipebrasil") {
  if (length(placa) != 1 || !placa_valida(placa)) {
    stop("Placa inv\u00e1lida: ", placa, call. = FALSE)
  }
  avisos = character()
  falhas = character()
  for (nome_da_fonte in fontes) {
    if (!(nome_da_fonte %in% FONTES_DE_PLACA)) {
      stop("Fonte desconhecida: ", nome_da_fonte, " (use ", paste(FONTES_DE_PLACA, collapse = ", "), ")", call. = FALSE)
    }
    consulta = tryCatch(
      if (nome_da_fonte == "tabelafipebrasil") consultar_tabelafipebrasil(placa) else consultar_parallelum(placa),
      veiculosbr_erro_consulta = function(erro) {
        falhas <<- c(falhas, paste0(nome_da_fonte, ": ", conditionMessage(erro)))
        "falhou"
      }
    )
    if (identical(consulta, "falhou")) {
      next
    }
    if (!is.null(consulta)) {
      avisos = c(avisos, consulta$avisos)
    }
    if (!is.null(consulta) && !is.null(consulta$veiculo)) {
      consulta$avisos = avisos
      consulta$falhas = falhas
      return(consulta)
    }
    falhas = c(falhas, paste0(nome_da_fonte, ": ", TEXTO_PLACA_NAO_ENCONTRADA))
  }
  list(veiculo = NULL, fipe = fipe_da_fonte_vazio(), avisos = avisos, falhas = falhas, ipva = ipva_vazio())
}

consultar_tabelafipebrasil = function(placa) {
  placa = placa_limpar(placa)
  resposta = baixar(paste0(ENDERECO_TABELAFIPEBRASIL, placa))
  if (resposta$status == 404L) {
    return(NULL)
  }
  ler_pagina_tabelafipebrasil(placa, resposta$texto)
}

# NULL quando a página diz que não achou a placa. Página que abriu e não deu para ler é erro de
# consulta: o site mudou, e isso não é o mesmo que a placa não existir.
ler_pagina_tabelafipebrasil = function(placa, html) {
  pagina = rvest::read_html(html)
  textos = textos_da_pagina(pagina)
  avisos = character()
  campos = ler_ficha(textos)
  if (length(campos) == 0) {
    resumos = rvest::html_attr(rvest::html_elements(pagina, "meta[content]"), "content")
    campos = ler_resumo_da_placa(placa, c(resumos, textos))
    avisos = AVISO_FICHA_PELO_RESUMO
  }
  if (length(campos) == 0 && pagina_diz_que_nao_achou(textos)) {
    return(NULL)
  }
  if (length(campos) == 0 || !pagina_cita_a_placa(placa, html)) {
    stop(erro_de_consulta(TEXTO_PAGINA_NAO_LIDA))
  }

  veiculo = montar_veiculo(
    placa = placa,
    fonte = FONTE_TABELAFIPEBRASIL,
    marca = campos[["marca"]],
    modelo = campos[["modelo"]],
    ano_fabricacao = ano_do_texto(campos[["ano_fabricacao"]]),
    ano_modelo = ano_do_texto(campos[["ano_modelo"]]),
    cor = campos[["cor"]],
    combustivel = campos[["combustivel"]],
    municipio = campos[["municipio"]],
    uf = campos[["uf"]],
    segmento = campos[["segmento"]],
    especie = campos[["especie"]],
    cilindrada = cilindrada_em_cc(campos[["cilindrada"]]),
    passageiros = numero_de_passageiros(campos[["passageiros"]]),
    peso_bruto_total = campos[["peso_bruto_total"]],
    importado = sim_ou_nao(campos[["importado"]]),
    final_do_chassi = final_do_chassi(campos[["chassi"]])
  )
  fipe = ler_codigos_fipe(textos, veiculo$marca, veiculo$modelo)
  ipva = montar_ipva(ler_ipva(textos), veiculo$uf)
  list(veiculo = veiculo, fipe = fipe, avisos = avisos, falhas = character(), ipva = ipva)
}

consultar_parallelum = function(placa) {
  placa = placa_limpar(placa)
  token = Sys.getenv("VEICULOSBR_FIPE_TOKEN")
  cabecalhos = if (token != "") list("X-Subscription-Token" = token) else list()
  resposta = baixar(paste0(ENDERECO_PARALLELUM_PLACA, placa), cabecalhos)
  consulta = if (resposta$status == 404L) NULL else ler_resposta_parallelum(placa, resposta$texto)

  nomes_dos_cabecalhos = tolower(names(resposta$cabecalhos))
  restantes = resposta$cabecalhos[nomes_dos_cabecalhos == "x-plate-quota-remaining"]
  if (length(restantes) > 0) {
    if (is.null(consulta)) {
      consulta = list(
        veiculo = NULL, fipe = fipe_da_fonte_vazio(), avisos = character(), falhas = character(), ipva = ipva_vazio()
      )
    }
    consulta$avisos = c(consulta$avisos, paste0("Parallelum: restam ", restantes[[1]], " consultas de placa neste m\u00eas."))
  }
  consulta
}

ler_resposta_parallelum = function(placa, texto_json) {
  dados = jsonlite::fromJSON(texto_json, simplifyVector = TRUE)
  if (texto_vazio(dados$brand) && texto_vazio(dados$model)) {
    return(NULL)
  }
  veiculo = montar_veiculo(
    placa = placa,
    fonte = FONTE_PARALLELUM_PLACA,
    marca = dados$brand,
    modelo = dados$model,
    # A API devolve um ano só: o de fabricação, conferido contra o tabelafipebrasil.
    ano_fabricacao = numero_inteiro(dados$year),
    cor = dados$color,
    combustivel = dados$fuel,
    municipio = dados$city,
    uf = dados$state,
    segmento = dados$segment,
    importado = if (is.logical(dados$imported) && length(dados$imported) == 1) dados$imported else NA,
    final_do_chassi = final_do_chassi(dados$chassis)
  )
  precos_da_api = dados$fipePrices
  if (length(precos_da_api) == 0) {
    fipe = fipe_da_fonte_vazio()
  } else {
    fipe = data.frame(codigo_fipe = precos_da_api$codeFipe, modelo = precos_da_api$model, preco = valor_em_reais(precos_da_api$price))
  }
  list(veiculo = veiculo, fipe = fipe, avisos = character(), falhas = character(), ipva = ipva_vazio())
}

# Campo que a fonte não mostra fica NA. segmento é o tipo do cadastro (Motocicleta, Automóvel...);
# especie, o uso (Passageiro, Carga...); peso_bruto_total vem como o site escreve, sem unidade.
montar_veiculo = function(placa, fonte, marca = NULL, modelo = NULL, ano_fabricacao = NA_integer_,
                          ano_modelo = NA_integer_, cor = NULL, combustivel = NULL, municipio = NULL,
                          uf = NULL, segmento = NULL, especie = NULL, cilindrada = NA_integer_,
                          passageiros = NA_integer_, peso_bruto_total = NULL, importado = NA,
                          final_do_chassi = NA_character_) {
  data.frame(
    placa = placa,
    fonte = fonte,
    marca = texto_ou_na(marca),
    modelo = texto_ou_na(modelo),
    ano_fabricacao = ano_fabricacao,
    ano_modelo = ano_modelo,
    cor = texto_ou_na(cor),
    combustivel = texto_ou_na(combustivel),
    municipio = texto_ou_na(municipio),
    uf = texto_ou_na(uf),
    segmento = texto_ou_na(segmento),
    especie = texto_ou_na(especie),
    cilindrada = cilindrada,
    passageiros = passageiros,
    peso_bruto_total = texto_ou_na(peso_bruto_total),
    importado = importado,
    final_do_chassi = final_do_chassi
  )
}

fipe_da_fonte_vazio = function() {
  data.frame(codigo_fipe = character(), modelo = character(), preco = numeric())
}

# O IPVA de cada estado como a página da placa mostrou: valor_venal vezes aliquota (em %). É estimativa:
# isenção (por idade, PcD, táxi...) e desconto à vista não entram. estado_da_placa diz se é o estado onde
# o veículo está registrado, o único que vale para ele.
montar_ipva = function(linhas, uf_da_placa) {
  if (texto_vazio(uf_da_placa)) {
    uf_da_placa = ""
  }
  data.frame(
    ano = linhas$ano,
    uf = linhas$uf,
    estado = linhas$estado,
    valor_venal = linhas$valor_venal,
    aliquota = linhas$aliquota,
    valor_ipva = linhas$valor_ipva,
    estado_da_placa = linhas$uf == toupper(uf_da_placa),
    fonte = rep(FONTE_TABELAFIPEBRASIL, nrow(linhas))
  )
}

ipva_vazio = function() {
  montar_ipva(ler_ipva(character()), NA_character_)
}

texto_vazio = function(texto) {
  is.null(texto) || length(texto) == 0 || is.na(texto) || texto == ""
}

texto_ou_na = function(texto) {
  if (texto_vazio(texto)) NA_character_ else as.character(texto)
}

numero_inteiro = function(texto) {
  if (texto_vazio(texto)) {
    return(NA_integer_)
  }
  numeros = gsub("[^0-9]", "", texto)
  if (numeros == "") NA_integer_ else as.integer(numeros)
}

# Em cc: "162 cc" vira 162 e "1.598 cc" vira 1598. Em litros ("1.6") fica NA: a conta seria aproximada.
cilindrada_em_cc = function(texto) {
  if (texto_vazio(texto)) {
    return(NA_integer_)
  }
  texto = trimws(texto)
  if (!grepl(CILINDRADA, texto, perl = TRUE, ignore.case = TRUE)) {
    return(NA_integer_)
  }
  numero = sub(CILINDRADA, "\\1", texto, perl = TRUE, ignore.case = TRUE)
  as.integer(gsub(".", "", numero, fixed = TRUE))
}

numero_de_passageiros = function(texto) {
  if (texto_vazio(texto)) {
    return(NA_integer_)
  }
  texto = trimws(texto)
  if (grepl("^[0-9]{1,3}$", texto)) as.integer(texto) else NA_integer_
}

sim_ou_nao = function(texto) {
  resposta = paste(palavras_do_nome(texto), collapse = " ")
  if (resposta %in% names(RESPOSTA_SIM_OU_NAO)) RESPOSTA_SIM_OU_NAO[[resposta]] else NA
}

final_do_chassi = function(texto) {
  if (texto_vazio(texto)) {
    return(NA_character_)
  }
  final = gsub("[^A-Z0-9]", "", toupper(texto))
  if (final == "") NA_character_ else final
}
