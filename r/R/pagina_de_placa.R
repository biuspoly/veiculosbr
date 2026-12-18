# Lê a página de placa pelo texto, não pela marcação HTML. Mesma regra do pacote em Python.
#
# O site troca a marcação de tempos em tempos (em dezembro de 2026 os rótulos
# passaram de <td> para <th>, e a tabela de preços virou lista). As palavras que
# ele mostra mudam bem menos, então tudo é achado por elas: a ficha pelos rótulos
# ("Marca", "Modelo"...), o preço pelo formato do código FIPE (000000-0), o IPVA
# pelo nome do estado depois do título "IPVA 2026" e, se a ficha sumir, o veículo
# pela frase que começa com a própria placa.

# Nome novo no site: acrescentar aqui. Vale o primeiro da lista que aparecer na ficha.
ROTULOS_DO_CAMPO = list(
  marca = "MARCA",
  modelo = "MODELO",
  ano_fabricacao = c("ANO", "ANO FABRICACAO", "ANO DE FABRICACAO"),
  ano_modelo = c("ANO MODELO", "ANO DO MODELO"),
  cor = "COR",
  combustivel = "COMBUSTIVEL",
  municipio = c("MUNICIPIO", "CIDADE"),
  uf = "UF",
  segmento = c("SEGMENTO", "TIPO VEICULO", "TIPO DE VEICULO", "TIPO DO VEICULO"),
  especie = c("ESPECIE VEICULO", "ESPECIE DO VEICULO", "ESPECIE"),
  cilindrada = "CILINDRADA",
  passageiros = "PASSAGEIROS",
  peso_bruto_total = "PESO BRUTO TOTAL",
  importado = "IMPORTADO",
  chassi = "CHASSI"
)
ROTULOS_CONHECIDOS = unlist(ROTULOS_DO_CAMPO, use.names = FALSE)
# Quantos textos desconhecidos seguidos a ficha pode ter no meio (um rótulo novo e o valor contam dois).
MAXIMO_DE_TEXTOS_DESCONHECIDOS = 4
TEXTOS_VISIVEIS = "//body//text()[not(ancestor::script or ancestor::style or ancestor::noscript or ancestor::select)]"

ANO = "(?:19|20)[0-9]{2}"
CODIGO_FIPE = "(?<![0-9])[0-9]{6}-[0-9](?![0-9])"
PRECO = "R\\$ ?[0-9][0-9.,]*"
MAXIMO_DE_TEXTOS_ATE_O_PRECO = 4

# Como o site escreve o estado na tabela de IPVA, sem acento e em maiúsculas.
UF_DO_ESTADO = c(
  "ACRE" = "AC", "ALAGOAS" = "AL", "AMAPA" = "AP", "AMAZONAS" = "AM", "BAHIA" = "BA", "CEARA" = "CE",
  "DISTRITO FEDERAL" = "DF", "ESPIRITO SANTO" = "ES", "GOIAS" = "GO", "MARANHAO" = "MA",
  "MATO GROSSO" = "MT", "MATO GROSSO DO SUL" = "MS", "MINAS GERAIS" = "MG", "PARA" = "PA",
  "PARAIBA" = "PB", "PARANA" = "PR", "PERNAMBUCO" = "PE", "PIAUI" = "PI", "RIO DE JANEIRO" = "RJ",
  "RIO GRANDE DO NORTE" = "RN", "RIO GRANDE DO SUL" = "RS", "RONDONIA" = "RO", "RORAIMA" = "RR",
  "SANTA CATARINA" = "SC", "SAO PAULO" = "SP", "SERGIPE" = "SE", "TOCANTINS" = "TO"
)
TITULO_DA_TABELA_DE_IPVA = paste0("^IPVA (", ANO, ")$")
# O que vem depois do nome do estado: valor venal, alíquota e IPVA ("R$ 17.309,00 2,00 % R$ 346,18").
LINHA_DA_TABELA_DE_IPVA = paste0(
  "^(?:R\\$ ?)?([0-9][0-9.]*,[0-9]{2}) ([0-9]{1,2}(?:,[0-9]+)?) ?% ",
  "(?:R\\$ ?)?([0-9][0-9.]*,[0-9]{2})"
)
MAXIMO_DE_TEXTOS_NA_LINHA_DO_IPVA = 6

# O que o site escreve em "Segmento" (até 2026) e em "Tipo Veiculo" (os tipos do cadastro do Senatran).
TIPO_PELO_SEGMENTO = c(
  AUTO = "carros", AUTOMOVEL = "carros", CARRO = "carros",
  MOTO = "motos", MOTOCICLETA = "motos", MOTONETA = "motos", CICLOMOTOR = "motos",
  CAMINHAO = "caminhoes", MICROONIBUS = "caminhoes", MICRO = "caminhoes"
)

tipo_pelo_segmento = function(segmento) {
  palavras = palavras_do_nome(segmento)
  if (length(palavras) == 0 || !(palavras[1] %in% names(TIPO_PELO_SEGMENTO))) {
    return(NA_character_)
  }
  unname(TIPO_PELO_SEGMENTO[palavras[1]])
}

# Os textos visíveis da página, na ordem em que aparecem. "Marca: Honda" vira dois textos.
textos_da_pagina = function(pagina) {
  encontrados = rvest::html_text(rvest::html_elements(pagina, xpath = TEXTOS_VISIVEIS))
  encontrados = trimws(gsub("[[:space:]\u00a0]+", " ", encontrados))
  textos = character()
  for (texto in encontrados[encontrados != ""]) {
    antes = sub(":.*$", "", texto)
    if (rotulo_do_texto(antes) %in% ROTULOS_CONHECIDOS) {
      depois = if (grepl(":", texto, fixed = TRUE)) trimws(sub("^[^:]*:", "", texto)) else ""
      textos = c(textos, antes, depois)
    } else {
      textos = c(textos, sub("^[: ]+", "", texto)) # "<b>Marca</b>: Honda" deixa os dois-pontos no valor
    }
  }
  textos[vapply(textos, rotulo_do_texto, character(1), USE.NAMES = FALSE) != ""]
}

# Os campos da ficha do veículo; lista vazia se a página não tem uma ficha com marca, modelo e ano.
# "Marca" e "Modelo" também aparecem no formulário de busca do site: a ficha é a
# sequência com mais rótulos seguidos de valor.
ler_ficha = function(textos) {
  rotulos = vapply(textos, rotulo_do_texto, character(1), USE.NAMES = FALSE)
  maior_sequencia = list()
  for (inicio in which(rotulos %in% ROTULOS_CONHECIDOS)) {
    sequencia = valores_a_partir_de(inicio, textos, rotulos)
    if (length(sequencia) > length(maior_sequencia)) {
      maior_sequencia = sequencia
    }
  }

  campos = list()
  for (campo in names(ROTULOS_DO_CAMPO)) {
    presentes = intersect(ROTULOS_DO_CAMPO[[campo]], names(maior_sequencia))
    if (length(presentes) > 0) {
      campos[[campo]] = maior_sequencia[[presentes[1]]]
    }
  }
  tem_ano = !is.na(ano_do_texto(campos[["ano_fabricacao"]])) || !is.na(ano_do_texto(campos[["ano_modelo"]]))
  if (all(c("marca", "modelo") %in% names(campos)) && tem_ano) campos else list()
}

valores_a_partir_de = function(inicio, textos, rotulos) {
  valores = list()
  rotulos_vistos = character()
  posicao = inicio
  desconhecidos = 0
  while (posicao <= length(textos) && desconhecidos <= MAXIMO_DE_TEXTOS_DESCONHECIDOS) {
    rotulo = rotulos[posicao]
    if (rotulo %in% rotulos_vistos) {
      break # rótulo repetido: começou outra parte da página
    }
    posicao = posicao + 1
    if (!(rotulo %in% ROTULOS_CONHECIDOS)) {
      desconhecidos = desconhecidos + 1
      next
    }
    rotulos_vistos = c(rotulos_vistos, rotulo)
    desconhecidos = 0
    if (posicao <= length(textos) && !(rotulos[posicao] %in% ROTULOS_CONHECIDOS)) {
      valores[[rotulo]] = textos[posicao]
      posicao = posicao + 1
    }
  }
  valores
}

# O plano B, quando a ficha some: "Placa ABC1D23 corresponde a moto Honda BIZ 125 2020 de cor
# Preta registrada em Maceió (AL)". A primeira palavra depois do tipo é tomada como a marca.
ler_resumo_da_placa = function(placa, textos) {
  frase = paste0(
    "(?i)placa ", substr(placa, 1, 3), "-?", substring(placa, 4), " corresponde a (?:uma? )?(.+?) (", ANO,
    ")(?= de cor| registrad| com |[.,]|$)(.*)"
  )
  for (texto in textos) {
    achado = partes_do_texto(frase, texto)
    if (length(achado) == 0) {
      next
    }
    palavras = strsplit(achado[2], " +")[[1]]
    campos = list(ano_fabricacao = achado[3])
    if (!is.na(tipo_pelo_segmento(palavras[1]))) {
      campos$segmento = palavras[1]
      palavras = palavras[-1]
    }
    if (length(palavras) < 2) {
      next
    }
    campos$marca = palavras[1]
    campos$modelo = paste(palavras[-1], collapse = " ")
    cor = partes_do_texto("de cor ([^ .,]+)", achado[4])
    if (length(cor) > 0) {
      campos$cor = cor[2]
    }
    lugar = partes_do_texto(" em ([^()]+) \\(([A-Z]{2})\\)", achado[4])
    if (length(lugar) > 0) {
      campos$municipio = lugar[2]
      campos$uf = lugar[3]
    }
    return(campos)
  }
  list()
}

# O código, o modelo e o preço de cada código FIPE que tem um preço logo depois.
ler_codigos_fipe = function(textos, marca, modelo) {
  fipe = fipe_da_fonte_vazio()
  posicoes = grep(CODIGO_FIPE, textos, perl = TRUE)
  fim_do_anterior = 0
  for (posicao in posicoes) {
    proximo_codigo = min(posicoes[posicoes > posicao], length(textos) + 1)
    ultimo = min(posicao + MAXIMO_DE_TEXTOS_ATE_O_PRECO, proximo_codigo - 1)
    com_preco = grep(PRECO, textos[posicao:ultimo], perl = TRUE)
    if (length(com_preco) == 0) {
      next
    }
    posicao_do_preco = posicao + com_preco[1] - 1
    # O nome do modelo já esteve depois do código (tabela) e antes dele (lista).
    entre_codigo_e_preco = textos[seq_len(length(textos)) > posicao & seq_len(length(textos)) < posicao_do_preco]
    primeiro_antes = max(fim_do_anterior + 1, posicao - MAXIMO_DE_TEXTOS_ATE_O_PRECO)
    antes_do_codigo = if (primeiro_antes < posicao) textos[(posicao - 1):primeiro_antes] else character()
    nome = mais_parecido_com_o_modelo(entre_codigo_e_preco, marca, modelo)
    if (is.na(nome)) {
      nome = mais_parecido_com_o_modelo(antes_do_codigo, marca, modelo)
    }
    fim_do_anterior = posicao_do_preco

    codigo = partes_do_texto(CODIGO_FIPE, textos[posicao])[1]
    if (!(codigo %in% fipe$codigo_fipe)) {
      preco = valor_em_reais(partes_do_texto(PRECO, textos[posicao_do_preco])[1])
      fipe = rbind(fipe, data.frame(codigo_fipe = codigo, modelo = if (is.na(nome)) "" else nome, preco = preco))
    }
  }
  fipe
}

# O texto mais parecido com o modelo do veículo; no empate, o primeiro (o mais perto do código).
mais_parecido_com_o_modelo = function(textos, marca, modelo) {
  rotulos = vapply(textos, rotulo_do_texto, character(1), USE.NAMES = FALSE)
  candidatos = textos[rotulos != rotulo_do_texto(marca) & !grepl(paste0("^", ANO, "$"), textos, perl = TRUE)]
  if (length(candidatos) == 0) NA_character_ else candidatos[which.max(semelhanca(modelo, candidatos))]
}

# Ano, UF, estado, valor venal, alíquota (em %) e IPVA de cada estado das tabelas "IPVA 2026",
# "IPVA 2027"... O estado só conta depois de um desses títulos: antes, o nome dele aparece em frases e menus.
ler_ipva = function(textos) {
  anos = integer()
  ufs = character()
  estados = character()
  valores_venais = numeric()
  aliquotas = numeric()
  valores_do_ipva = numeric()
  ano_da_tabela = NA_integer_
  for (posicao in seq_along(textos)) {
    rotulo = rotulo_do_texto(textos[posicao])
    titulo = partes_do_texto(TITULO_DA_TABELA_DE_IPVA, rotulo)
    if (length(titulo) > 0) {
      ano_da_tabela = as.integer(titulo[2])
      next
    }
    if (is.na(ano_da_tabela) || !(rotulo %in% names(UF_DO_ESTADO))) {
      next
    }
    uf = unname(UF_DO_ESTADO[rotulo])
    if (any(anos == ano_da_tabela & ufs == uf)) {
      next
    }
    ultimo = min(posicao + MAXIMO_DE_TEXTOS_NA_LINHA_DO_IPVA, length(textos))
    if (posicao < length(textos)) {
      seguintes = paste(textos[(posicao + 1):ultimo], collapse = " ")
    } else {
      seguintes = ""
    }
    valores = partes_do_texto(LINHA_DA_TABELA_DE_IPVA, seguintes)
    if (length(valores) == 0) {
      next
    }
    anos = c(anos, ano_da_tabela)
    ufs = c(ufs, uf)
    estados = c(estados, textos[posicao])
    valores_venais = c(valores_venais, valor_em_reais(valores[2]))
    aliquotas = c(aliquotas, valor_em_reais(valores[3]))
    valores_do_ipva = c(valores_do_ipva, valor_em_reais(valores[4]))
  }
  data.frame(
    ano = anos, uf = ufs, estado = estados, valor_venal = valores_venais, aliquota = aliquotas,
    valor_ipva = valores_do_ipva
  )
}

# A página é mesmo desta placa? Vale também o outro formato (ABC1234 e ABC1C34 são a mesma).
pagina_cita_a_placa = function(placa, html) {
  sem_hifen = gsub("-", "", toupper(html), fixed = TRUE)
  formatos = c(placa, placa_para_mercosul(placa), placa_para_antiga(placa))
  for (formato in formatos[!is.na(formatos)]) {
    if (grepl(formato, sem_hifen, fixed = TRUE)) {
      return(TRUE)
    }
  }
  FALSE
}

pagina_diz_que_nao_achou = function(textos) {
  tudo = paste(vapply(textos, rotulo_do_texto, character(1)), collapse = " ")
  grepl("PLACA( [A-Z]{3} ?[0-9][A-Z0-9][0-9]{2})? NAO ENCONTRADA", tudo) ||
    grepl("NAO FOI ENCONTRADA INFORMACAO PARA A PLACA", tudo, fixed = TRUE)
}

ano_do_texto = function(texto) {
  if (texto_vazio(texto)) {
    return(NA_integer_)
  }
  ano = partes_do_texto(paste0("(?<![0-9])", ANO, "(?![0-9])"), texto)
  if (length(ano) == 0) NA_integer_ else as.integer(ano[1])
}

rotulo_do_texto = function(texto) {
  paste(palavras_do_nome(texto), collapse = " ")
}

# O trecho que casou e os grupos dele; vazio se não casou.
partes_do_texto = function(padrao, texto) {
  regmatches(texto, regexec(padrao, texto, perl = TRUE))[[1]]
}
