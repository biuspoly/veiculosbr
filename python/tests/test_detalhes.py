"""O que não está nos casos compartilhados: leitores, rede e as cópias de dados/ e casos/."""

import filecmp
from pathlib import Path

import pytest

import veiculosbr
from veiculosbr import fipe_anos, fipe_candidatos, fipe_marcas, fipe_modelos, fipe_por_placa, fipe_preco, rede
from veiculosbr.fipe import codigo_do_combustivel, valor_em_reais
from veiculosbr.fipe_placa import AVISO_IPVA, _avisos_do_ipva
from veiculosbr.fontes_placa import (
    _cilindrada,
    _importado,
    _passageiros,
    ler_pagina_tabelafipebrasil,
    ler_resposta_parallelum,
    placa_consultar,
)
from veiculosbr.pagina_de_placa import tipo_pelo_segmento
from veiculosbr.rede import ErroDeConsulta, RespostaNaoGravada, baixar, nome_do_arquivo_gravado

RAIZ = Path(__file__).resolve().parents[2]


def test_valor_em_reais():
    assert valor_em_reais("R$ 257.276,00") == 257276.0
    assert valor_em_reais("R$ 7.191,50") == 7191.5
    assert valor_em_reais("") is None
    assert valor_em_reais(None) is None


def test_tipo_pelo_segmento():
    assert tipo_pelo_segmento("Auto") == "carros"
    assert tipo_pelo_segmento("Moto") == "motos"
    assert tipo_pelo_segmento("Caminhão") == "caminhoes"
    assert tipo_pelo_segmento("Motocicleta") == "motos"
    assert tipo_pelo_segmento("Automóvel") == "carros"
    assert tipo_pelo_segmento("Caminhão Trator") == "caminhoes"
    assert tipo_pelo_segmento("Outros") is None
    assert tipo_pelo_segmento(None) is None


def test_nome_do_arquivo_gravado():
    assert (nome_do_arquivo_gravado("https://fipe.parallelum.com.br/api/v2/cars/brands")
            == "parallelum_cars_brands")
    assert (nome_do_arquivo_gravado("https://www.tabelafipebrasil.com/placa/ZZA1B23")
            == "tabelafipebrasil_placa_ZZA1B23")


def test_resposta_que_nao_foi_gravada():
    with pytest.raises(RespostaNaoGravada):
        baixar("https://exemplo.invalido/nada")


def test_espera_entre_consultas_ao_mesmo_site(monkeypatch):
    esperas = []
    monkeypatch.setattr(rede.time, "sleep", esperas.append)
    monkeypatch.setattr(rede.time, "monotonic", lambda: 100.0)
    monkeypatch.setattr(rede, "_ultima_consulta_por_site", {})
    for site in ["fipe.parallelum.com.br", "www.tabelafipebrasil.com", "exemplo.invalido"]:
        rede._esperar_a_vez_do_site(site)
        rede._esperar_a_vez_do_site(site)
    assert esperas == [1.5, 3.0]


def test_codigo_do_combustivel():
    assert codigo_do_combustivel("Gasolina") == "1"
    assert codigo_do_combustivel("Alcool") == "2"
    assert codigo_do_combustivel("Alcool / Gasolina") == "5"
    assert codigo_do_combustivel("Flex") == "5"
    assert codigo_do_combustivel("Elétrico") is None
    assert codigo_do_combustivel(None) is None


def test_pagina_que_diz_que_nao_achou_e_pagina_ilegivel():
    pagina = "<html><body><p>Placa ZZE5F67 não encontrada</p></body></html>"
    assert ler_pagina_tabelafipebrasil("ZZE5F67", pagina) is None
    with pytest.raises(ErroDeConsulta, match="pode ter mudado"):
        ler_pagina_tabelafipebrasil("ZZE5F67", "<html><body>nada</body></html>")


FICHA_SEM_TABELA = (
    "<html><body><h1>ZZE-5F67</h1><p>Marca: Honda</p><p><b>Modelo</b>: BIZ 125</p><p>Potência: 9 cv</p>"
    "<dl><dt>Ano Modelo</dt><dd>2020</dd><dt>Cor</dt><dd></dd><dt>UF</dt><dd>SP</dd></dl>"
    "<div><em>Cód. 811111-1</em><p>BIZ 125 ES</p><b>R$ 12.000,00</b></div>"
    "<div><em>Cód. 811112-0</em><p>BIZ 125 KS</p><b>R$ 11.000,00</b></div></body></html>"
)


def test_mesma_leitura_com_outra_marcacao():
    consulta = ler_pagina_tabelafipebrasil("ZZE5F67", FICHA_SEM_TABELA)
    veiculo = consulta.veiculo
    assert (veiculo.marca, veiculo.modelo, veiculo.ano_modelo) == ("Honda", "BIZ 125", 2020)
    assert (veiculo.cor, veiculo.uf) == (None, "SP")
    assert [(fipe.codigo_fipe, fipe.modelo, fipe.preco) for fipe in consulta.fipe] == [
        ("811111-1", "BIZ 125 ES", 12000.0), ("811112-0", "BIZ 125 KS", 11000.0)]


def test_pagina_de_outra_placa_nao_vale():
    with pytest.raises(ErroDeConsulta):
        ler_pagina_tabelafipebrasil("ZZA9Z99", FICHA_SEM_TABELA)


def test_marcacao_de_dezembro_de_2026():
    consulta = placa_consultar("ZZH1A23")
    veiculo = consulta.veiculo
    assert (veiculo.ano_fabricacao, veiculo.cor, veiculo.segmento) == (2002, None, "Motocicleta")
    assert (veiculo.municipio, veiculo.uf, veiculo.final_do_chassi) == ("Campinas", "SP", "00005")
    assert (veiculo.especie, veiculo.cilindrada, veiculo.passageiros) == ("Passageiro", 125, 2)
    assert (veiculo.peso_bruto_total, veiculo.importado) == ("29", False)
    assert [fipe.modelo for fipe in consulta.fipe] == ["CG 125 CARGO/ CARGO KS/125i CARGO"]


FICHA_COM_IPVA = (
    "<html><body><h1>ZZE-5F67</h1><p>Marca: Honda</p><p>Modelo: BIZ 125</p>"
    "<dl><dt>Ano Modelo</dt><dd>2020</dd><dt>UF</dt><dd>AL</dd></dl>"
    "<p>Não há IPVA desta moto em Alagoas.</p><p>Bahia</p><p>R$ 1,00 1,00 % R$ 0,01</p>"
    "<h3>IPVA 2026</h3><table><tr><th>Bahia</th><td>R$ 9.000,00</td><td>1,00 %</td><td>R$ 90,00</td></tr>"
    "<tr><th>Bahia</th><td>R$ 2,00</td><td>1,00 %</td><td>R$ 0,02</td></tr>"
    "<tr><th>Sergipe</th><td>sem dado</td></tr></table>"
    "<h3>IPVA 2027</h3><table><tr><th>Bahia</th><td>R$ 9.100,00</td><td>1,5 %</td><td>R$ 136,50</td></tr>"
    "</table></body></html>"
)


def test_ipva_so_depois_do_titulo_e_um_por_estado_e_ano():
    ipva = ler_pagina_tabelafipebrasil("ZZE5F67", FICHA_COM_IPVA).ipva
    assert [(linha.ano, linha.uf, linha.estado, linha.valor_venal, linha.aliquota, linha.valor_ipva)
            for linha in ipva] == [(2026, "BA", "Bahia", 9000.0, 1.0, 90.0),
                                   (2027, "BA", "Bahia", 9100.0, 1.5, 136.5)]
    assert not any(linha.estado_da_placa for linha in ipva)
    assert ipva[0].fonte.startswith("tabelafipebrasil.com")


def test_avisos_do_ipva():
    ipva = ler_pagina_tabelafipebrasil("ZZE5F67", FICHA_COM_IPVA).ipva
    assert _avisos_do_ipva(ipva, "AL") == [
        AVISO_IPVA, "A página não mostra o IPVA do estado da placa (AL), só o dos outros estados."]
    assert _avisos_do_ipva(ipva, None) == [AVISO_IPVA]
    assert _avisos_do_ipva([], "AL") == []
    assert ler_resposta_parallelum("ZZF6G78", '{"brand": "HONDA"}').ipva == []


def test_campos_que_a_pagina_nao_mostra_ficam_vazios():
    veiculo = placa_consultar("ZZL4D56").veiculo
    assert veiculo.cor == "Branca"
    assert (veiculo.especie, veiculo.cilindrada, veiculo.passageiros) == (None, None, None)
    assert (veiculo.peso_bruto_total, veiculo.importado) == (None, None)


def test_cilindrada_passageiros_e_importado():
    assert [_cilindrada(texto) for texto in ["162 cc", "1.598 cc", "999", "50CC", "1.6", "", None]] == [
        162, 1598, 999, 50, None, None, None]
    assert [_passageiros(texto) for texto in ["2", " 5 ", "dois", None]] == [2, 5, None, None]
    assert [_importado(texto) for texto in ["Não", "SIM", "talvez", None]] == [False, True, None, None]


def test_importado_pelo_parallelum():
    assert ler_resposta_parallelum("ZZF6G78", '{"brand": "HONDA", "imported": true}').veiculo.importado is True
    assert ler_resposta_parallelum("ZZF6G78", '{"brand": "HONDA"}').veiculo.importado is None


def test_veiculo_pela_frase_de_resumo():
    veiculo = placa_consultar("ZZJ2B34").veiculo
    assert (veiculo.marca, veiculo.modelo, veiculo.ano_fabricacao) == ("Honda", "CG 125 CARGO", 2003)
    assert (veiculo.cor, veiculo.municipio, veiculo.uf, veiculo.segmento) == ("Branca", "Campinas", "SP", "moto")


def test_campos_lidos_da_pagina():
    consulta = placa_consultar("ZZB2C34")
    assert consulta.veiculo.modelo == "15.190 CRM 4X2 4P"
    assert consulta.veiculo.combustivel == "Diesel"
    assert consulta.veiculo.final_do_chassi == "Z000002"
    assert [fipe.codigo_fipe for fipe in consulta.fipe] == ["515134-1", "515151-1"]
    assert consulta.veiculo.fonte.startswith("tabelafipebrasil.com")


def test_placa_invalida_e_fonte_desconhecida():
    with pytest.raises(ValueError):
        placa_consultar("AB12")
    with pytest.raises(ValueError):
        placa_consultar("ZZA1B23", fontes=["outra"])


def test_catalogo():
    marcas = {marca.nome: marca.codigo for marca in fipe_marcas("caminhoes")}
    assert marcas["VOLKSWAGEN"] == "115"
    precos = fipe_preco("caminhoes", "515134-1", 2018)
    assert [(preco.ano_modelo, preco.preco) for preco in precos] == [(2018, 257276.0)]
    assert precos[0].fonte.startswith("Tabela FIPE, pela API do Parallelum")
    with pytest.raises(ValueError):
        fipe_marcas("barcos")


def test_catalogo_desconhecido_e_nenhum_catalogo_respondendo():
    with pytest.raises(ValueError, match="Catálogo desconhecido"):
        fipe_por_placa("ZZA1B23", catalogo_preco="outro")
    with pytest.raises(ValueError, match="ao menos um"):
        fipe_candidatos("motos", "HONDA", "BIZ", 2020, catalogo_preco=[])
    with pytest.raises(ErroDeConsulta):
        fipe_candidatos("motos", "HONDA", "BIZ", 1999, catalogo_preco=["parallelum", "tabelafipe"])


def test_fonte_tabelafipe_no_catalogo():
    marcas = fipe_marcas("motos", fonte="tabelafipe")
    assert (len(marcas), marcas[0].codigo, marcas[0].nome) == (107, "adly", "ADLY")
    modelos = fipe_modelos("motos", "honda", fonte="tabelafipe")
    assert (len(modelos), modelos[0].codigo, modelos[0].nome) == (196, "adv-150", "ADV 150")

    anos = fipe_anos("caminhoes", "515134-1", fonte="tabelafipe")
    assert [(ano.codigo, ano.nome) for ano in anos[:2]] == [("2020-3", "2020 Diesel"), ("2019-3", "2019 Diesel")]
    assert len(anos) == 9
    for ano in (2018, "2018-3"):
        precos = fipe_preco("caminhoes", "515134-1", ano, fonte="tabelafipe")
        assert [(preco.codigo_fipe, preco.ano_modelo, preco.preco) for preco in precos] == [("515134-1", 2018, 254079.0)]
        assert (precos[0].referencia, precos[0].fonte) == ("dezembro de 2026", "Tabela FIPE, dados via tabelafipe.info")
    assert fipe_preco("caminhoes", "515134-1", "2018-1", fonte="tabelafipe") == []
    assert fipe_preco("carros", "515134-1", 2018, fonte="tabelafipe") == []  # o código é de caminhão


def test_fonte_tabelafipe_com_zero_km():
    anos = fipe_anos("motos", "811171-5", fonte="tabelafipe")
    assert (anos[0].codigo, anos[0].nome) == ("32000-1", "32000 Gasolina")
    precos = fipe_preco("motos", "811171-5", 32000, fonte="tabelafipe")
    assert [(preco.ano_modelo, preco.preco) for preco in precos] == [(32000, 23016.0)]


def test_fonte_desconhecida_no_catalogo():
    with pytest.raises(ValueError, match="fonte deve ser"):
        fipe_marcas("motos", fonte="outra")
    with pytest.raises(ValueError, match="fonte deve ser"):
        fipe_preco("motos", "811171-5", 2020, fonte=["parallelum", "tabelafipe"])


def test_tudo_exportado_existe():
    for nome in veiculosbr.__all__:
        assert hasattr(veiculosbr, nome), nome


@pytest.mark.parametrize("origem,copia", [
    (RAIZ / "dados", RAIZ / "python" / "src" / "veiculosbr" / "dados"),
    (RAIZ / "dados", RAIZ / "r" / "inst" / "extdata"),
    (RAIZ / "casos", RAIZ / "r" / "tests" / "testthat" / "casos"),
])
def test_copias_iguais(origem, copia):
    """Mudou dados/ ou casos/ e esqueceu de rodar ferramentas/sincronizar.py."""
    arquivos_na_origem = sorted(arquivo.relative_to(origem) for arquivo in origem.rglob("*") if arquivo.is_file())
    arquivos_na_copia = sorted(arquivo.relative_to(copia) for arquivo in copia.rglob("*") if arquivo.is_file())
    assert arquivos_na_origem == arquivos_na_copia
    for arquivo in arquivos_na_origem:
        assert filecmp.cmp(origem / arquivo, copia / arquivo, shallow=False), arquivo


@pytest.mark.parametrize("nome", ["README.md", "LICENSE"])
def test_arquivo_do_python_igual_ao_da_raiz(nome):
    assert filecmp.cmp(RAIZ / nome, RAIZ / "python" / nome, shallow=False)
