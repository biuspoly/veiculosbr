# Preço FIPE a partir da placa, com TODOS os candidatos quando houver dúvida.
# Mesmo caminho do pacote em Python (veja ?fipe_por_placa).

AVISO_GERAL = paste0(
  "Valor estimado a partir da placa: a identifica\u00e7\u00e3o do modelo pode estar errada. ",
  "Confira marca, modelo e ano-modelo antes de usar."
)
SEMELHANCA_MINIMA_DA_MARCA = 0.6
# O cadastro da placa e a FIPE descrevem cabine, tração e portas de jeitos diferentes, então
# a nota de quem é o certo pode ser baixa: valem todos os que ficam perto do melhor.
SEMELHANCA_MINIMA_DO_MODELO = 0.3
DISTANCIA_MAXIMA_ATE_O_MELHOR = 0.15
MAXIMO_DE_CANDIDATOS = 10
ORIGEM_BUSCA_NO_CATALOGO = c(
  parallelum = "busca por semelhan\u00e7a no cat\u00e1logo FIPE",
  tabelafipe = "busca por semelhan\u00e7a no cat\u00e1logo FIPE (dados via tabelafipe.info)"
)
AVISO_PRECO_SEM_CONFERIR = "O pre\u00e7o \u00e9 o que a fonte da placa mostrou, sem conferir em outro cat\u00e1logo FIPE."
AVISO_SEM_PRECO = paste0(
  "A fonte da placa n\u00e3o mostrou o c\u00f3digo FIPE, e nenhum outro cat\u00e1logo de pre\u00e7o ",
  "respondeu."
)
AVISO_TABELAFIPE = paste0(
  "Pre\u00e7os do cat\u00e1logo: dados via tabelafipe.info (Tabela FIPE), um site independente, ",
  "sem liga\u00e7\u00e3o com a FIPE."
)
AVISO_IPVA = paste0(
  "IPVA estimado pelo tabelafipebrasil.com (valor venal vezes a al\u00edquota de cada estado): ",
  "isen\u00e7\u00e3o e desconto n\u00e3o entram, e vale s\u00f3 o do estado onde o ve\u00edculo est\u00e1 registrado."
)
# Na FIPE, estes podem estar em carros (Hilux) ou em caminhões (Daily): quem decide é o catálogo.
SEGMENTOS_QUE_NAO_DIZEM_O_TIPO = c("CAMINHONETE", "CAMIONETA", "UTILITARIO")

#' Preço FIPE a partir da placa
#'
#' O caminho:
#' 1. a placa vai às fontes (abaixo) e volta o veículo: marca,
#'    modelo, ano e, às vezes, os códigos FIPE que a fonte achou;
#' 2. com `conferir = TRUE`, cada código da fonte é procurado no catálogo FIPE
#'    no ano-modelo do veículo (o preço do catálogo vem com o mês de referência);
#' 3. se a fonte não trouxe nenhum código, o pacote procura no catálogo os
#'    modelos da mesma marca e ano com nome parecido e devolve
#'    todos os que ficam perto do melhor ([fipe_candidatos()]).
#'
#' Sem o ano-modelo (só o de fabricação), procura nos dois anos possíveis: o
#' veículo fabricado em 2017 pode ser modelo 2017 ou 2018. Sem o tipo (carro,
#' moto ou caminhão), escolhe o tipo em que a marca e o modelo mais se parecem.
#'
#' As fontes do veículo pela placa, tentadas na ordem de `fontes`:
#' - `"tabelafipebrasil"` (padrão): a página pública
#'   `https://www.tabelafipebrasil.com/placa/<placa>`. O pacote espera 3
#'   segundos entre consultas e, se o site recusar (limite de consultas), fica
#'   10 minutos sem consultá-lo. A página é lida pelas palavras ("Marca",
#'   "Modelo", o código FIPE), não pela marcação. Se ela abrir e não der para ler,
#'   o aviso diz isso, em vez de "placa não encontrada".
#' - `"parallelum"` (só quando pedida): a busca por placa da API do Parallelum,
#'   em teste. A cota é de 5 consultas por mês sem token e 10 com o token
#'   gratuito (`VEICULOSBR_FIPE_TOKEN`); o pacote avisa quantas sobraram.
#'
#' Nenhuma das duas é oficial (nem Senatran, nem Detran, nem FIPE). Placa com o
#' cadastro errado ou desatualizado na origem vem errada aqui também.
#'
#' **O nome do modelo no cadastro da placa raramente é igual ao da FIPE.** Por
#' isso todo candidato diz de onde veio (`origem`), a `confianca` e a nota de
#' `semelhanca`, e os avisos dizem que o valor pode estar errado:
#' - `"alta"`: a fonte indicou um código só, e ele existe no catálogo no
#'   ano-modelo do veículo;
#' - `"media"`: a fonte indicou mais de um código, ou não deu para conferir;
#' - `"baixa"`: o código veio da busca por semelhança no catálogo.
#'
#' **IPVA.** A página do tabelafipebrasil mostra o IPVA estimado do veículo em
#' cada estado: o valor venal (cada estado tem a sua tabela) vezes a alíquota.
#' O IPVA não muda com a placa, e sim com o modelo, o ano e o estado do
#' registro; só o deste último vale para o veículo (`estado_da_placa`). Isenção
#' (por idade, PcD, táxi...) e desconto à vista não entram. Nem todo estado
#' aparece (em dezembro de 2026 faltavam Alagoas, Ceará, Mato Grosso e
#' Rondônia), e a busca do Parallelum não traz IPVA.
#'
#' @param placa Uma placa.
#' @param fontes As fontes de placa, na ordem: `"tabelafipebrasil"` e/ou `"parallelum"`.
#' @param conferir Conferir no catálogo FIPE os códigos que a fonte indicou.
#' @param maximo_candidatos Quantos candidatos, no máximo, a busca por
#'   semelhança devolve.
#' @param catalogo_preco De onde vem o preço, na ordem em que são tentados (o
#'   seguinte só entra se o anterior falhar, por exemplo quando a cota do dia
#'   acaba):
#'   - `"parallelum"`: a API do Parallelum;
#'   - `"tabelafipe"`: a API pública do tabelafipe.info, um site independente;
#'   - `"tabelafipebrasil"`: o preço que a página da placa mostrou, sem
#'     conferir em outro lugar (confiança média, sem o mês de referência).
#' @return Uma lista com `placa`, `veiculo` (`data.frame` de uma linha ou
#'   `NULL`, com `placa`, `fonte`, `marca`, `modelo`, `ano_fabricacao`,
#'   `ano_modelo`, `cor`, `combustivel`, `municipio`, `uf`, `segmento` (o tipo
#'   do cadastro: Motocicleta, Automóvel...), `especie` (Passageiro, Carga...),
#'   `cilindrada` (em cc), `passageiros`, `peso_bruto_total` (como o site
#'   escreve, porque ele não diz a unidade), `importado` e `final_do_chassi`;
#'   o que a fonte não mostra fica `NA`), `candidatos` (`data.frame` com `codigo_fipe`, `modelo_fipe`,
#'   `ano_modelo`, `combustivel`, `preco`, `referencia`, `semelhanca`,
#'   `confianca`, `origem` e `conferido_no_catalogo`), `ipva` (`data.frame`
#'   com `ano`, `uf`, `estado`, `valor_venal`, `aliquota` (em %), `valor_ipva`,
#'   `estado_da_placa` e `fonte`, na ordem do site; vazio quando a página não
#'   mostra), `avisos` e `falhas`.
#' @source Veja a seção "De onde vêm os dados" em [veiculosbr].
#' @examples
#' \dontrun{
#' # Vai à internet
#' resultado = fipe_por_placa("ABC1D23")
#' resultado$veiculo
#' resultado$candidatos
#' resultado$ipva[resultado$ipva$estado_da_placa, ]
#' resultado$avisos
#' }
#' @export
fipe_por_placa = function(placa, fontes = "tabelafipebrasil", conferir = TRUE,
                          maximo_candidatos = MAXIMO_DE_CANDIDATOS,
                          catalogo_preco = c("parallelum", "tabelafipe", "tabelafipebrasil")) {
  catalogos = validar_catalogos(catalogo_preco, CATALOGOS_PELA_PLACA)
  consulta = placa_consultar(placa, fontes)
  resultado = list(
    placa = placa_limpar(placa),
    veiculo = consulta$veiculo,
    candidatos = candidatos_vazios(),
    ipva = consulta$ipva,
    avisos = consulta$avisos,
    falhas = consulta$falhas
  )
  if (is.null(consulta$veiculo)) {
    resultado$avisos = c(resultado$avisos, aviso_sem_veiculo(resultado$falhas))
    return(resultado)
  }

  veiculo = consulta$veiculo
  resultado$avisos = c(AVISO_GERAL, resultado$avisos)

  anos_modelo = anos_modelo_possiveis(veiculo)
  if (is.na(veiculo$ano_modelo) && length(anos_modelo) > 0) {
    resultado$avisos = c(resultado$avisos, paste0(
      "A fonte n\u00e3o informou o ano-modelo: procurado em ", anos_modelo[1], " e ", anos_modelo[2],
      ", os dois poss\u00edveis para o ano de fabrica\u00e7\u00e3o."
    ))
  }

  algum_respondeu = FALSE
  for (catalogo in catalogos) {
    if (catalogo == PAGINA_DA_PLACA) {
      if (nrow(consulta$fipe) > 0 && veiculo$fonte == FONTE_TABELAFIPEBRASIL) {
        break
      }
      next
    }
    achado = tryCatch(
      procurar_no_catalogo(consulta, anos_modelo, conferir, maximo_candidatos, catalogo),
      veiculosbr_erro_consulta = function(erro) list(falha = conditionMessage(erro))
    )
    if (is.null(achado$falha)) {
      resultado$candidatos = achado$candidatos
      resultado$avisos = c(resultado$avisos, achado$avisos)
      algum_respondeu = TRUE
      break
    }
    resultado$falhas = c(resultado$falhas, paste0("cat\u00e1logo FIPE: ", achado$falha))
  }
  # Nenhum catálogo respondeu (ou a vez é da página): o preço que a fonte da placa já mostrou não se perde.
  if (!algum_respondeu && nrow(consulta$fipe) > 0) {
    da_fonte = candidatos_da_fonte(consulta, NA_character_, anos_modelo, FALSE, NA_character_)
    resultado$candidatos = da_fonte$candidatos
    resultado$avisos = c(resultado$avisos, AVISO_PRECO_SEM_CONFERIR)
  } else if (!algum_respondeu) {
    resultado$avisos = c(resultado$avisos, AVISO_SEM_PRECO)
  }

  if (nrow(resultado$candidatos) > 1) {
    resultado$avisos = c(resultado$avisos, paste0(
      nrow(resultado$candidatos), " pre\u00e7os da FIPE podem ser deste ve\u00edculo: todos est\u00e3o na lista."
    ))
  }
  resultado$avisos = c(resultado$avisos, avisos_do_ipva(resultado$ipva, veiculo$uf))
  rownames(resultado$candidatos) = NULL
  resultado
}

avisos_do_ipva = function(ipva, uf_da_placa) {
  if (nrow(ipva) == 0) {
    return(character())
  }
  avisos = AVISO_IPVA
  if (!texto_vazio(uf_da_placa) && !any(ipva$estado_da_placa)) {
    avisos = c(avisos, paste0(
      "A p\u00e1gina n\u00e3o mostra o IPVA do estado da placa (", uf_da_placa, "), s\u00f3 o dos outros estados."
    ))
  }
  avisos
}

procurar_no_catalogo = function(consulta, anos_modelo, conferir, maximo_candidatos, catalogo) {
  veiculo = consulta$veiculo
  tipo_e_avisos = tipo_do_veiculo(veiculo, catalogo)
  avisos = tipo_e_avisos$avisos
  tipo = tipo_e_avisos$tipo
  if (is.na(tipo)) {
    return(list(candidatos = candidatos_vazios(), avisos = avisos))
  }

  if (nrow(consulta$fipe) > 0) {
    da_fonte = candidatos_da_fonte(consulta, tipo, anos_modelo, conferir, catalogo)
    candidatos = da_fonte$candidatos
    avisos = c(avisos, da_fonte$avisos)
  } else {
    candidatos = candidatos_vazios()
    for (ano_modelo in anos_modelo) {
      candidatos = rbind(candidatos, candidatos_do_catalogo(
        catalogo, tipo, veiculo$marca, veiculo$modelo, ano_modelo, veiculo$combustivel,
        maximo_candidatos, SEMELHANCA_MINIMA_DO_MODELO
      ))
    }
    if (nrow(candidatos) == 0) {
      avisos = c(avisos, "Nenhum modelo parecido na tabela FIPE para esta marca e ano.")
    }
  }
  if (catalogo == "tabelafipe" && any(!is.na(candidatos$referencia))) {
    avisos = c(avisos, AVISO_TABELAFIPE)
  }
  list(candidatos = candidatos, avisos = avisos)
}

#' Modelos da FIPE parecidos com marca e modelo
#'
#' Procura no catálogo FIPE a marca mais parecida (nota mínima 0,6) e, dentro
#' dela, os modelos que existem no ano-modelo pedido. Devolve todos os que
#' ficam a até 0,15 da nota do melhor (e acima de `semelhanca_minima`), com o
#' preço de cada um. Todos com `confianca = "baixa"`.
#'
#' @param tipo `"carros"`, `"motos"` ou `"caminhoes"`.
#' @param marca,modelo Como aparecem no cadastro da placa.
#' @param ano_modelo O ano-modelo.
#' @param combustivel O combustível, se souber (ajuda a escolher o ano certo).
#' @param maximo_candidatos Quantos candidatos, no máximo.
#' @param semelhanca_minima A nota mínima de semelhança (de 0 a 1).
#' @param catalogo_preco `"parallelum"` e/ou `"tabelafipe"`, na ordem. O segundo
#'   só entra se o primeiro falhar.
#' @return Um `data.frame` com as colunas de candidatos de [fipe_por_placa()].
#' @source A API pública do Parallelum (<https://fipe.parallelum.com.br>) e, se
#'   ela falhar, a do tabelafipe.info
#'   (<https://tabelafipe.info/api-tabela-fipe>).
#' @examples
#' \dontrun{
#' fipe_candidatos("motos", "HONDA", "CG 150 JOB", 2005, "Gasolina")
#' fipe_candidatos("motos", "HONDA", "CG 150 JOB", 2005, "Gasolina", catalogo_preco = "tabelafipe")
#' }
#' @export
fipe_candidatos = function(tipo, marca, modelo, ano_modelo, combustivel = NA,
                           maximo_candidatos = MAXIMO_DE_CANDIDATOS,
                           semelhanca_minima = SEMELHANCA_MINIMA_DO_MODELO,
                           catalogo_preco = c("parallelum", "tabelafipe")) {
  catalogos = validar_catalogos(catalogo_preco)
  for (catalogo in catalogos) {
    candidatos = tryCatch(
      candidatos_do_catalogo(catalogo, tipo, marca, modelo, ano_modelo, combustivel, maximo_candidatos, semelhanca_minima),
      veiculosbr_erro_consulta = function(erro) erro
    )
    if (is.data.frame(candidatos)) {
      return(candidatos)
    }
  }
  stop(candidatos) # nenhum catálogo respondeu: vale o erro do último
}

candidatos_do_catalogo = function(catalogo, tipo, marca, modelo, ano_modelo, combustivel,
                                  maximo_candidatos, semelhanca_minima) {
  if (is.na(ano_modelo)) {
    return(candidatos_vazios())
  }
  codigo_da_marca = codigo_da_marca(catalogo, tipo, marca)
  if (is.na(codigo_da_marca)) {
    return(candidatos_vazios())
  }

  modelos = modelos_do_ano_no_catalogo(catalogo, tipo, codigo_da_marca, ano_modelo, combustivel)
  if (nrow(modelos) == 0) {
    return(candidatos_vazios())
  }
  modelos$nota = semelhanca(modelo, modelos$nome)
  modelos = modelos[modelos$nota >= semelhanca_minima, ]
  if (nrow(modelos) == 0) {
    return(candidatos_vazios())
  }

  # method = "radix": a mesma ordem de texto do Python, sem depender do idioma do computador.
  ordem = order(-modelos$nota, modelos$nome, method = "radix")
  perto_do_melhor = modelos$nota[ordem] >= max(modelos$nota) - DISTANCIA_MAXIMA_ATE_O_MELHOR
  escolhidos = utils::head(ordem[perto_do_melhor], maximo_candidatos)

  candidatos = lapply(escolhidos, function(posicao) {
    preco = preco_do_modelo_no_catalogo(
      catalogo, tipo, codigo_da_marca, modelos$codigo[posicao], modelos$codigo_do_ano[posicao], combustivel
    )
    if (nrow(preco) == 0) {
      return(NULL)
    }
    data.frame(
      codigo_fipe = preco$codigo_fipe,
      modelo_fipe = preco$modelo,
      ano_modelo = preco$ano_modelo,
      combustivel = preco$combustivel,
      preco = preco$preco,
      referencia = preco$referencia,
      semelhanca = modelos$nota[posicao],
      confianca = "baixa",
      origem = unname(ORIGEM_BUSCA_NO_CATALOGO[catalogo]),
      conferido_no_catalogo = NA
    )
  })
  candidatos = Filter(Negate(is.null), candidatos)
  if (length(candidatos) == 0) {
    return(candidatos_vazios())
  }
  candidatos = do.call(rbind, candidatos)
  # O Parallelum já separa os modelos pelo combustível; o tabelafipe.info só diz o combustível junto do preço.
  do_combustivel = mesmo_combustivel(candidatos$combustivel, combustivel)
  if (any(do_combustivel)) candidatos[do_combustivel, ] else candidatos
}

# Só é "não encontrada" quando alguma fonte respondeu dizendo isso; site que recusou não respondeu nada.
aviso_sem_veiculo = function(falhas) {
  if (any(endsWith(falhas, TEXTO_PLACA_NAO_ENCONTRADA))) {
    return("Placa n\u00e3o encontrada nas fontes que responderam.")
  }
  if (any(endsWith(falhas, TEXTO_PAGINA_NAO_LIDA))) {
    return(paste0(
      "A fonte respondeu, mas o pacote n\u00e3o conseguiu ler a p\u00e1gina (o site pode ter mudado): ",
      "isso n\u00e3o quer dizer que a placa n\u00e3o exista. Procure uma vers\u00e3o nova do pacote."
    ))
  }
  paste0(
    "Nenhuma fonte respondeu agora, ent\u00e3o a placa nem chegou a ser consultada: ",
    "veja as falhas e tente mais tarde."
  )
}

candidatos_vazios = function() {
  data.frame(
    codigo_fipe = character(), modelo_fipe = character(), ano_modelo = integer(),
    combustivel = character(), preco = numeric(), referencia = character(), semelhanca = numeric(),
    confianca = character(), origem = character(), conferido_no_catalogo = logical()
  )
}

anos_modelo_possiveis = function(veiculo) {
  if (!is.na(veiculo$ano_modelo)) {
    return(veiculo$ano_modelo)
  }
  if (!is.na(veiculo$ano_fabricacao)) {
    return(c(veiculo$ano_fabricacao, veiculo$ano_fabricacao + 1L))
  }
  integer()
}

tipo_do_veiculo = function(veiculo, catalogo) {
  tipo = tipo_pelo_segmento(veiculo$segmento)
  if (!is.na(tipo)) {
    return(list(tipo = tipo, avisos = character()))
  }
  palavras_do_segmento = palavras_do_nome(veiculo$segmento)
  if (length(palavras_do_segmento) > 0 && !(palavras_do_segmento[1] %in% SEGMENTOS_QUE_NAO_DIZEM_O_TIPO)) {
    aviso = paste0("A tabela FIPE n\u00e3o cobre este tipo de ve\u00edculo (", veiculo$segmento, ").")
    return(list(tipo = NA_character_, avisos = aviso))
  }

  pelo_catalogo = tipo_pelo_catalogo(catalogo, veiculo$marca, veiculo$modelo)
  if (is.na(pelo_catalogo$tipo)) {
    aviso = paste0(
      "A fonte n\u00e3o disse se \u00e9 carro, moto ou caminh\u00e3o, e a marca e o modelo n\u00e3o aparecem ",
      "na tabela FIPE de nenhum dos tr\u00eas."
    )
    return(list(tipo = NA_character_, avisos = aviso))
  }
  aviso = paste0(
    "A fonte n\u00e3o disse se \u00e9 carro, moto ou caminh\u00e3o: pela marca e pelo modelo, parece ",
    pelo_catalogo$tipo, " (semelhan\u00e7a ", pelo_catalogo$nota, ")."
  )
  list(tipo = pelo_catalogo$tipo, avisos = aviso)
}

tipo_pelo_catalogo = function(catalogo, marca, modelo) {
  melhor_tipo = NA_character_
  melhor_nota = 0
  for (tipo in names(TIPO_NA_API)) {
    codigo = codigo_da_marca(catalogo, tipo, marca)
    if (is.na(codigo)) {
      next
    }
    modelos = modelos_do_catalogo(catalogo, tipo, codigo)
    nota = if (nrow(modelos) == 0) 0 else max(semelhanca(modelo, modelos$nome))
    if (nota > melhor_nota) {
      melhor_tipo = tipo
      melhor_nota = nota
    }
  }
  if (melhor_nota < SEMELHANCA_MINIMA_DO_MODELO) {
    return(list(tipo = NA_character_, nota = melhor_nota))
  }
  list(tipo = melhor_tipo, nota = melhor_nota)
}

candidatos_da_fonte = function(consulta, tipo, anos_modelo, conferir, catalogo) {
  veiculo = consulta$veiculo
  avisos = character()
  confianca_da_fonte = if (nrow(consulta$fipe) == 1 && length(anos_modelo) == 1) "alta" else "media"
  # Sem conferir, os dois anos possíveis dariam o mesmo preço da fonte duas vezes: fica um só.
  anos_a_conferir = if (conferir && length(anos_modelo) > 0) anos_modelo else veiculo$ano_modelo

  candidatos = list()
  for (linha in seq_len(nrow(consulta$fipe))) {
    fipe_da_fonte = consulta$fipe[linha, ]
    for (ano_modelo in anos_a_conferir) {
      candidato = data.frame(
        codigo_fipe = fipe_da_fonte$codigo_fipe,
        modelo_fipe = fipe_da_fonte$modelo,
        ano_modelo = as.integer(ano_modelo),
        combustivel = veiculo$combustivel,
        preco = fipe_da_fonte$preco,
        referencia = NA_character_,
        semelhanca = semelhanca(veiculo$modelo, fipe_da_fonte$modelo),
        confianca = confianca_da_fonte,
        origem = veiculo$fonte,
        conferido_no_catalogo = FALSE
      )
      if (conferir && !is.na(ano_modelo)) {
        preco_no_catalogo = preco_do_codigo_no_catalogo(
          catalogo, tipo, fipe_da_fonte$codigo_fipe, ano_modelo, veiculo$combustivel
        )
        if (nrow(preco_no_catalogo) > 0) {
          candidato$preco = preco_no_catalogo$preco[1]
          candidato$referencia = preco_no_catalogo$referencia[1]
          candidato$combustivel = preco_no_catalogo$combustivel[1]
          candidato$conferido_no_catalogo = TRUE
        } else if (length(anos_a_conferir) == 1) {
          avisos = c(avisos, paste0(
            "O c\u00f3digo ", fipe_da_fonte$codigo_fipe, " n\u00e3o tem o ano-modelo ", ano_modelo,
            " no cat\u00e1logo FIPE: o pre\u00e7o \u00e9 o que a fonte mostrou."
          ))
        } else {
          next # dos dois anos possíveis, este não existe para o código
        }
      }
      if (!candidato$conferido_no_catalogo && candidato$confianca == "alta") {
        candidato$confianca = "media"
      }
      candidatos = c(candidatos, list(candidato))
    }
  }
  if (length(candidatos) == 0) {
    return(list(candidatos = candidatos_vazios(), avisos = avisos))
  }
  candidatos = do.call(rbind, candidatos)
  ano_para_ordenar = ifelse(is.na(candidatos$ano_modelo), 0L, candidatos$ano_modelo)
  ordem = order(-candidatos$semelhanca, candidatos$codigo_fipe, ano_para_ordenar, method = "radix")
  list(candidatos = candidatos[ordem, ], avisos = avisos)
}

codigo_da_marca = function(catalogo, tipo, marca) {
  marcas = marcas_do_catalogo(catalogo, tipo)
  if (nrow(marcas) == 0) {
    return(NA_character_)
  }
  notas = semelhanca(marca, marcas$nome)
  # Empate: fica a primeira da lista, como no Python.
  melhor = which.max(notas)
  if (notas[melhor] >= SEMELHANCA_MINIMA_DA_MARCA) marcas$codigo[melhor] else NA_character_
}
