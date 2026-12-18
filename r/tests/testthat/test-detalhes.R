# O que não está nos casos compartilhados: leitores e rede.

test_that("valor em reais", {
  expect_identical(valor_em_reais("R$ 257.276,00"), 257276)
  expect_identical(valor_em_reais("R$ 7.191,50"), 7191.5)
  expect_identical(valor_em_reais(""), NA_real_)
  expect_identical(valor_em_reais(NA), NA_real_)
})

test_that("tipo pelo segmento", {
  expect_identical(tipo_pelo_segmento("Auto"), "carros")
  expect_identical(tipo_pelo_segmento("Moto"), "motos")
  expect_identical(tipo_pelo_segmento("Caminh\u00e3o"), "caminhoes")
  expect_identical(tipo_pelo_segmento("Motocicleta"), "motos")
  expect_identical(tipo_pelo_segmento("Autom\u00f3vel"), "carros")
  expect_identical(tipo_pelo_segmento("Caminh\u00e3o Trator"), "caminhoes")
  expect_identical(tipo_pelo_segmento("Outros"), NA_character_)
  expect_identical(tipo_pelo_segmento(NA), NA_character_)
})

test_that("nome do arquivo gravado igual ao do Python", {
  expect_identical(
    nome_do_arquivo_gravado("https://fipe.parallelum.com.br/api/v2/cars/brands"),
    "parallelum_cars_brands"
  )
  expect_identical(
    nome_do_arquivo_gravado("https://www.tabelafipebrasil.com/placa/ZZA1B23"),
    "tabelafipebrasil_placa_ZZA1B23"
  )
})

test_that("resposta que n\u00e3o foi gravada vira erro de consulta", {
  expect_error(baixar("https://exemplo.invalido/nada"), class = "veiculosbr_resposta_nao_gravada")
})

test_that("c\u00f3digo do combust\u00edvel", {
  expect_identical(codigo_do_combustivel("Gasolina"), "1")
  expect_identical(codigo_do_combustivel("Alcool"), "2")
  expect_identical(codigo_do_combustivel("Alcool / Gasolina"), "5")
  expect_identical(codigo_do_combustivel("Flex"), "5")
  expect_identical(codigo_do_combustivel("El\u00e9trico"), NA_character_)
  expect_identical(codigo_do_combustivel(NA), NA_character_)
})

test_that("p\u00e1gina que diz que n\u00e3o achou e p\u00e1gina ileg\u00edvel", {
  pagina = "<html><body><p>Placa ZZE5F67 n\u00e3o encontrada</p></body></html>"
  expect_null(ler_pagina_tabelafipebrasil("ZZE5F67", pagina))
  expect_error(
    ler_pagina_tabelafipebrasil("ZZE5F67", "<html><body>nada</body></html>"),
    "pode ter mudado", class = "veiculosbr_erro_consulta"
  )
})

FICHA_SEM_TABELA = paste0(
  "<html><body><h1>ZZE-5F67</h1><p>Marca: Honda</p><p><b>Modelo</b>: BIZ 125</p><p>Pot\u00eancia: 9 cv</p>",
  "<dl><dt>Ano Modelo</dt><dd>2020</dd><dt>Cor</dt><dd></dd><dt>UF</dt><dd>SP</dd></dl>",
  "<div><em>C\u00f3d. 811111-1</em><p>BIZ 125 ES</p><b>R$ 12.000,00</b></div>",
  "<div><em>C\u00f3d. 811112-0</em><p>BIZ 125 KS</p><b>R$ 11.000,00</b></div></body></html>"
)

test_that("mesma leitura com outra marca\u00e7\u00e3o", {
  consulta = ler_pagina_tabelafipebrasil("ZZE5F67", FICHA_SEM_TABELA)
  expect_identical(consulta$veiculo$marca, "Honda")
  expect_identical(consulta$veiculo$modelo, "BIZ 125")
  expect_identical(consulta$veiculo$ano_modelo, 2020L)
  expect_identical(consulta$veiculo$cor, NA_character_)
  expect_identical(consulta$veiculo$uf, "SP")
  expect_identical(consulta$fipe$codigo_fipe, c("811111-1", "811112-0"))
  expect_identical(consulta$fipe$modelo, c("BIZ 125 ES", "BIZ 125 KS"))
  expect_identical(consulta$fipe$preco, c(12000, 11000))
})

test_that("p\u00e1gina de outra placa n\u00e3o vale", {
  expect_error(ler_pagina_tabelafipebrasil("ZZA9Z99", FICHA_SEM_TABELA), class = "veiculosbr_erro_consulta")
})

test_that("marca\u00e7\u00e3o de dezembro de 2026", {
  consulta = placa_consultar("ZZH1A23")
  expect_identical(consulta$veiculo$ano_fabricacao, 2002L)
  expect_identical(consulta$veiculo$cor, NA_character_)
  expect_identical(consulta$veiculo$segmento, "Motocicleta")
  expect_identical(consulta$veiculo$municipio, "Campinas")
  expect_identical(consulta$veiculo$uf, "SP")
  expect_identical(consulta$veiculo$final_do_chassi, "00005")
  expect_identical(consulta$veiculo$especie, "Passageiro")
  expect_identical(consulta$veiculo$cilindrada, 125L)
  expect_identical(consulta$veiculo$passageiros, 2L)
  expect_identical(consulta$veiculo$peso_bruto_total, "29")
  expect_identical(consulta$veiculo$importado, FALSE)
  expect_identical(consulta$fipe$modelo, "CG 125 CARGO/ CARGO KS/125i CARGO")
})

FICHA_COM_IPVA = paste0(
  "<html><body><h1>ZZE-5F67</h1><p>Marca: Honda</p><p>Modelo: BIZ 125</p>",
  "<dl><dt>Ano Modelo</dt><dd>2020</dd><dt>UF</dt><dd>AL</dd></dl>",
  "<p>N\u00e3o h\u00e1 IPVA desta moto em Alagoas.</p><p>Bahia</p><p>R$ 1,00 1,00 % R$ 0,01</p>",
  "<h3>IPVA 2026</h3><table><tr><th>Bahia</th><td>R$ 9.000,00</td><td>1,00 %</td><td>R$ 90,00</td></tr>",
  "<tr><th>Bahia</th><td>R$ 2,00</td><td>1,00 %</td><td>R$ 0,02</td></tr>",
  "<tr><th>Sergipe</th><td>sem dado</td></tr></table>",
  "<h3>IPVA 2027</h3><table><tr><th>Bahia</th><td>R$ 9.100,00</td><td>1,5 %</td><td>R$ 136,50</td></tr>",
  "</table></body></html>"
)

test_that("IPVA s\u00f3 depois do t\u00edtulo, e um por estado e ano", {
  ipva = ler_pagina_tabelafipebrasil("ZZE5F67", FICHA_COM_IPVA)$ipva
  expect_identical(ipva$ano, c(2026L, 2027L))
  expect_identical(ipva$uf, c("BA", "BA"))
  expect_identical(ipva$estado, c("Bahia", "Bahia"))
  expect_identical(ipva$valor_venal, c(9000, 9100))
  expect_identical(ipva$aliquota, c(1, 1.5))
  expect_identical(ipva$valor_ipva, c(90, 136.5))
  expect_identical(ipva$estado_da_placa, c(FALSE, FALSE))
  expect_true(all(startsWith(ipva$fonte, "tabelafipebrasil.com")))
})

test_that("avisos do IPVA", {
  ipva = ler_pagina_tabelafipebrasil("ZZE5F67", FICHA_COM_IPVA)$ipva
  expect_identical(avisos_do_ipva(ipva, "AL"), c(
    AVISO_IPVA, "A p\u00e1gina n\u00e3o mostra o IPVA do estado da placa (AL), s\u00f3 o dos outros estados."
  ))
  expect_identical(avisos_do_ipva(ipva, NA_character_), AVISO_IPVA)
  expect_identical(avisos_do_ipva(ipva_vazio(), "AL"), character())
  expect_identical(nrow(ler_resposta_parallelum("ZZF6G78", '{"brand": "HONDA"}')$ipva), 0L)
})

test_that("campos que a p\u00e1gina n\u00e3o mostra ficam vazios", {
  veiculo = placa_consultar("ZZL4D56")$veiculo
  expect_identical(veiculo$cor, "Branca")
  expect_identical(veiculo$especie, NA_character_)
  expect_identical(veiculo$cilindrada, NA_integer_)
  expect_identical(veiculo$passageiros, NA_integer_)
  expect_identical(veiculo$peso_bruto_total, NA_character_)
  expect_identical(veiculo$importado, NA)
})

test_that("cilindrada, passageiros e importado", {
  textos_de_cilindrada = list("162 cc", "1.598 cc", "999", "50CC", "1.6", "", NULL)
  expect_identical(
    vapply(textos_de_cilindrada, cilindrada_em_cc, integer(1)),
    c(162L, 1598L, 999L, 50L, NA, NA, NA)
  )
  textos_de_passageiros = list("2", " 5 ", "dois", NULL)
  expect_identical(vapply(textos_de_passageiros, numero_de_passageiros, integer(1)), c(2L, 5L, NA, NA))
  textos_de_importado = list("N\u00e3o", "SIM", "talvez", NULL)
  expect_identical(vapply(textos_de_importado, sim_ou_nao, logical(1)), c(FALSE, TRUE, NA, NA))
})

test_that("importado pelo Parallelum", {
  expect_identical(ler_resposta_parallelum("ZZF6G78", '{"brand": "HONDA", "imported": true}')$veiculo$importado, TRUE)
  expect_identical(ler_resposta_parallelum("ZZF6G78", '{"brand": "HONDA"}')$veiculo$importado, NA)
})

test_that("ve\u00edculo pela frase de resumo", {
  veiculo = placa_consultar("ZZJ2B34")$veiculo
  expect_identical(veiculo$marca, "Honda")
  expect_identical(veiculo$modelo, "CG 125 CARGO")
  expect_identical(veiculo$ano_fabricacao, 2003L)
  expect_identical(veiculo$cor, "Branca")
  expect_identical(veiculo$municipio, "Campinas")
  expect_identical(veiculo$uf, "SP")
  expect_identical(veiculo$segmento, "moto")
})

test_that("campos lidos da p\u00e1gina", {
  consulta = placa_consultar("ZZB2C34")
  expect_identical(consulta$veiculo$modelo, "15.190 CRM 4X2 4P")
  expect_identical(consulta$veiculo$combustivel, "Diesel")
  expect_identical(consulta$veiculo$final_do_chassi, "Z000002")
  expect_identical(consulta$fipe$codigo_fipe, c("515134-1", "515151-1"))
  expect_true(startsWith(consulta$veiculo$fonte, "tabelafipebrasil.com"))
})

test_that("placa inv\u00e1lida e fonte desconhecida", {
  expect_error(placa_consultar("AB12"), "Placa inv")
  expect_error(placa_consultar("ZZA1B23", fontes = "outra"), "Fonte desconhecida")
})

test_that("cat\u00e1logo", {
  marcas = fipe_marcas("caminhoes")
  expect_identical(marcas$codigo[marcas$nome == "VOLKSWAGEN"], "115")
  precos = fipe_preco("caminhoes", "515134-1", 2018)
  expect_identical(precos$ano_modelo, 2018L)
  expect_identical(precos$preco, 257276)
  expect_true(startsWith(precos$fonte, "Tabela FIPE, pela API do Parallelum"))
  expect_error(fipe_marcas("barcos"), "tipo deve ser")
})

test_that("cat\u00e1logo desconhecido e nenhum cat\u00e1logo respondendo", {
  expect_error(fipe_por_placa("ZZA1B23", catalogo_preco = "outro"), "logo desconhecido")
  expect_error(fipe_candidatos("motos", "HONDA", "BIZ", 2020, catalogo_preco = character()), "ao menos um")
  expect_error(
    fipe_candidatos("motos", "HONDA", "BIZ", 1999, catalogo_preco = c("parallelum", "tabelafipe")),
    class = "veiculosbr_erro_consulta"
  )
})

test_that("fonte tabelafipe no cat\u00e1logo", {
  marcas = fipe_marcas("motos", fonte = "tabelafipe")
  expect_identical(nrow(marcas), 107L)
  expect_identical(c(marcas$codigo[1], marcas$nome[1]), c("adly", "ADLY"))
  modelos = fipe_modelos("motos", "honda", fonte = "tabelafipe")
  expect_identical(nrow(modelos), 196L)
  expect_identical(c(modelos$codigo[1], modelos$nome[1]), c("adv-150", "ADV 150"))

  anos = fipe_anos("caminhoes", "515134-1", fonte = "tabelafipe")
  expect_identical(nrow(anos), 9L)
  expect_identical(anos$codigo[1:2], c("2020-3", "2019-3"))
  expect_identical(anos$nome[1:2], c("2020 Diesel", "2019 Diesel"))
  for (ano in list(2018, "2018-3")) {
    precos = fipe_preco("caminhoes", "515134-1", ano, fonte = "tabelafipe")
    expect_identical(precos$codigo_fipe, "515134-1")
    expect_identical(precos$ano_modelo, 2018L)
    expect_identical(precos$preco, 254079)
    expect_identical(precos$referencia, "dezembro de 2026")
    expect_identical(precos$fonte, "Tabela FIPE, dados via tabelafipe.info")
  }
  expect_identical(nrow(fipe_preco("caminhoes", "515134-1", "2018-1", fonte = "tabelafipe")), 0L)
  expect_identical(nrow(fipe_preco("carros", "515134-1", 2018, fonte = "tabelafipe")), 0L) # o código é de caminhão
})

test_that("fonte tabelafipe com zero km", {
  anos = fipe_anos("motos", "811171-5", fonte = "tabelafipe")
  expect_identical(c(anos$codigo[1], anos$nome[1]), c("32000-1", "32000 Gasolina"))
  precos = fipe_preco("motos", "811171-5", 32000, fonte = "tabelafipe")
  expect_identical(precos$ano_modelo, 32000L)
  expect_identical(precos$preco, 23016)
})

test_that("fonte desconhecida no cat\u00e1logo", {
  expect_error(fipe_marcas("motos", fonte = "outra"), "fonte deve ser")
  expect_error(fipe_preco("motos", "811171-5", 2020, fonte = c("parallelum", "tabelafipe")), "fonte deve ser")
})

test_that("fun\u00e7\u00f5es de placa aceitam vetor", {
  expect_identical(placa_valida(c("ABC1234", "x", NA)), c(TRUE, FALSE, FALSE))
  expect_identical(placa_uf(c("ABC1234", "PIA1B11")), c("PR", "PI"))
  expect_identical(renavam_valido(c("94613459057", "1")), c(TRUE, FALSE))
})
