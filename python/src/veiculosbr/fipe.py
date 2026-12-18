"""Tabela FIPE pelo catálogo: marca, modelo, ano e preço, de uma de duas fontes.

- "parallelum" (o padrão): a API pública do Parallelum
  (https://fipe.parallelum.com.br/api/v2), que repete os dados da Fundação
  Instituto de Pesquisas Econômicas (FIPE). Sem token: 500 consultas por dia. Com
  o token gratuito de https://fipe.api.br na variável VEICULOSBR_FIPE_TOKEN, 1.000
  (https://fipe.api.br/docs/api). Aceita até 50 consultas por minuto.
- "tabelafipe": a API pública do tabelafipe.info (https://tabelafipe.info/api-tabela-fipe),
  um site independente que repete a tabela FIPE. Sem cadastro, 60 consultas por
  minuto; pede para ser citado.

Entre duas consultas ao mesmo site, o pacote espera 1,5 s. Uma fonte por vez,
sem trocar sozinho: o código da marca e o do modelo mudam de uma para a outra (a
Honda é "80" no Parallelum e "honda" no tabelafipe.info). O código FIPE e o
código do ano (2018-3) são os mesmos nas duas.
"""

from __future__ import annotations

import json
import os
import re
from dataclasses import asdict, dataclass

from .rede import baixar
from .semelhanca import palavras_do_nome

ENDERECO_DA_API = "https://fipe.parallelum.com.br/api/v2"
FONTE_DO_CATALOGO = "Tabela FIPE, pela API do Parallelum (fipe.parallelum.com.br)"
TIPO_NA_API = {"carros": "cars", "motos": "motorcycles", "caminhoes": "trucks"}
CODIGO_DO_COMBUSTIVEL = {"gasolina": "1", "alcool": "2", "etanol": "2", "diesel": "3", "flex": "5"}
ANO_DO_ZERO_KM = 32000  # convenção da FIPE para o preço do veículo novo
FONTES_DO_CATALOGO = ("parallelum", "tabelafipe")
ENDERECO_TABELAFIPE = "https://api.tabelafipe.info/api/v1"
FONTE_TABELAFIPE = "Tabela FIPE, dados via tabelafipe.info"
# O número do combustível no código do ano do Parallelum (2018-3 é 2018 a diesel).
# O tabelafipe.info escreve só o nome, e o pacote monta o mesmo código.
COMBUSTIVEL_NO_CODIGO_DO_ANO = {"GASOLINA": "1", "ALCOOL": "2", "DIESEL": "3", "ELETRICO": "4",
                                "FLEX": "5", "HIBRIDO": "6"}


@dataclass
class ItemDoCatalogo:
    codigo: str
    nome: str


@dataclass
class PrecoFipe:
    codigo_fipe: str
    marca: str
    modelo: str
    ano_modelo: int
    combustivel: str
    preco: float
    referencia: str
    fonte: str = FONTE_DO_CATALOGO

    def para_dict(self) -> dict:
        return asdict(self)


def valor_em_reais(texto) -> float | None:
    """'R$ 257.276,00' -> 257276.0"""
    numeros = re.sub(r"[^0-9,]", "", str(texto or ""))
    if not numeros:
        return None
    return float(numeros.replace(",", "."))


def codigo_do_combustivel(combustivel) -> str | None:
    codigos = {CODIGO_DO_COMBUSTIVEL.get(palavra.lower()) for palavra in palavras_do_nome(combustivel)} - {None}
    if {"1", "2"} <= codigos:
        return CODIGO_DO_COMBUSTIVEL["flex"]  # o cadastro da placa escreve "Alcool / Gasolina"
    return max(codigos, default=None)


def fipe_referencias() -> list[ItemDoCatalogo]:
    """Os meses da tabela FIPE (o código de cada mês e o nome dele)."""
    return [ItemDoCatalogo(item["code"], item["month"]) for item in _consultar("/references")]


def fipe_marcas(tipo: str, fonte: str = "parallelum") -> list[ItemDoCatalogo]:
    """fonte: "parallelum" ou "tabelafipe". O código da marca é o daquela fonte."""
    if validar_fonte(fonte) == "tabelafipe":
        validar_tipo(tipo)
        return itens_do_tabelafipe(consultar_tabelafipe(f"/{tipo}/marcas"), "brands")
    return _itens(_consultar(f"/{_tipo_na_api(tipo)}/brands"))


def fipe_modelos(tipo: str, marca: str, fonte: str = "parallelum") -> list[ItemDoCatalogo]:
    """marca é o código da marca (veja fipe_marcas), da mesma fonte."""
    if validar_fonte(fonte) == "tabelafipe":
        validar_tipo(tipo)
        return itens_do_tabelafipe(consultar_tabelafipe(f"/{tipo}/{marca}/modelos"), "models")
    return _itens(_consultar(f"/{_tipo_na_api(tipo)}/brands/{marca}/models"))


def fipe_anos_da_marca(tipo: str, marca: str) -> list[ItemDoCatalogo]:
    """Os anos (com o combustível, ex. 2018-3) que a marca tem na tabela."""
    return _itens(_consultar(f"/{_tipo_na_api(tipo)}/brands/{marca}/years"))


def fipe_modelos_do_ano(tipo: str, marca: str, ano: str) -> list[ItemDoCatalogo]:
    """Só os modelos da marca que existem naquele ano (ano no formato 2018-3)."""
    return _itens(_consultar(f"/{_tipo_na_api(tipo)}/brands/{marca}/years/{ano}/models"))


def fipe_anos(tipo: str, codigo_fipe: str, fonte: str = "parallelum") -> list[ItemDoCatalogo]:
    if validar_fonte(fonte) == "tabelafipe":
        anos = {}
        for linha in _linhas_do_codigo_no_tabelafipe(tipo, codigo_fipe):
            anos.setdefault(codigo_do_ano_da_linha(linha), f"{linha['model_year']} {linha['fuel_name']}")
        return [ItemDoCatalogo(codigo, nome) for codigo, nome in anos.items()]
    return _itens(_consultar(f"/{_tipo_na_api(tipo)}/{codigo_fipe}/years"))


def fipe_preco(tipo: str, codigo_fipe: str, ano, fonte: str = "parallelum") -> list[PrecoFipe]:
    """ano: 2018 traz todos os combustíveis daquele ano; '2018-3' traz só aquele."""
    if validar_fonte(fonte) == "tabelafipe":
        linhas = linhas_do_ano(_linhas_do_codigo_no_tabelafipe(tipo, codigo_fipe), ano)
        return [preco_da_linha(linha) for linha in linhas]
    codigos_de_ano = _codigos_do_ano(fipe_anos(tipo, codigo_fipe), ano)
    precos = []
    for codigo_do_ano in codigos_de_ano:
        detalhe = _consultar(f"/{_tipo_na_api(tipo)}/{codigo_fipe}/years/{codigo_do_ano}")
        if detalhe:
            precos.append(_preco_do_detalhe(detalhe))
    return precos


def fipe_precos_da_marca(tipo: str, marca: str, ano, fonte: str = "parallelum") -> list[PrecoFipe]:
    """Os preços de todos os modelos da marca num ano, já com o código FIPE de cada um.

    Uma consulta por modelo (mais uma ou duas): uma marca grande leva mais de um minuto e
    pesa na cota diária. ano: 2018
    traz todos os combustíveis daquele ano; '2018-3' traz só aquele.
    """
    if validar_fonte(fonte) == "tabelafipe":
        validar_tipo(tipo)
        so_o_ano = str(ano).split("-")[0]
        precos = []
        modelos = itens_do_tabelafipe(consultar_tabelafipe(f"/{tipo}/{marca}/modelos?ano={so_o_ano}"), "models")
        for modelo in modelos:
            linhas = consultar_tabelafipe(f"/{tipo}/{marca}/{modelo.codigo}/anos").get("years", [])
            precos += [preco_da_linha(linha) for linha in linhas_do_ano(linhas, ano)]
        return precos
    precos = []
    for codigo_do_ano in _codigos_do_ano(fipe_anos_da_marca(tipo, marca), ano):
        for modelo in fipe_modelos_do_ano(tipo, marca, codigo_do_ano):
            preco = fipe_preco_do_modelo(tipo, marca, modelo.codigo, codigo_do_ano)
            if preco is not None:
                precos.append(preco)
    return precos


def fipe_preco_do_modelo(tipo: str, marca: str, modelo: str, ano: str) -> PrecoFipe | None:
    """O preço pelo código do modelo (não o código FIPE), como a busca de candidatos acha."""
    detalhe = _consultar(f"/{_tipo_na_api(tipo)}/brands/{marca}/models/{modelo}/years/{ano}")
    return _preco_do_detalhe(detalhe) if detalhe else None


def _codigos_do_ano(anos: list[ItemDoCatalogo], ano) -> list[str]:
    if isinstance(ano, str) and "-" in ano:
        return [item.codigo for item in anos if item.codigo == ano]
    return [item.codigo for item in anos if item.codigo.split("-")[0] == str(ano)]


def _preco_do_detalhe(detalhe: dict) -> PrecoFipe:
    return PrecoFipe(
        codigo_fipe=detalhe["codeFipe"],
        marca=detalhe["brand"],
        modelo=detalhe["model"],
        ano_modelo=int(detalhe["modelYear"]),
        combustivel=detalhe["fuel"],
        preco=valor_em_reais(detalhe["price"]),
        referencia=detalhe["referenceMonth"],
    )


def _itens(lista: list[dict]) -> list[ItemDoCatalogo]:
    return [ItemDoCatalogo(str(item["code"]), item["name"]) for item in lista]


def validar_tipo(tipo: str) -> None:
    if tipo not in TIPO_NA_API:
        raise ValueError(f"tipo deve ser um destes: {', '.join(TIPO_NA_API)} (veio {tipo!r})")


def validar_fonte(fonte) -> str:
    if not isinstance(fonte, str) or fonte not in FONTES_DO_CATALOGO:
        raise ValueError(f"fonte deve ser uma destas: {', '.join(FONTES_DO_CATALOGO)} (veio {fonte!r})")
    return fonte


def codigo_do_ano_da_linha(linha: dict) -> str:
    """2018 a diesel vira "2018-3", como no Parallelum; combustível desconhecido fica só "2018"."""
    combustivel = COMBUSTIVEL_NO_CODIGO_DO_ANO.get(" ".join(palavras_do_nome(linha["fuel_name"])))
    return f"{linha['model_year']}-{combustivel}" if combustivel else str(linha["model_year"])


def linhas_do_ano(linhas: list[dict], ano) -> list[dict]:
    """As linhas do tabelafipe.info daquele ano: 2018 fica com todos os combustíveis; '2018-3', só com aquele."""
    com_preco = [linha for linha in linhas if linha.get("value_cents") is not None]
    if isinstance(ano, str) and "-" in ano:
        return [linha for linha in com_preco if codigo_do_ano_da_linha(linha) == ano]
    return [linha for linha in com_preco if str(linha["model_year"]) == str(ano)]


def preco_da_linha(linha: dict) -> PrecoFipe:
    return PrecoFipe(
        codigo_fipe=linha["codigo_fipe"], marca=linha["brand_name"], modelo=linha["model_name"],
        ano_modelo=int(linha["model_year"]), combustivel=linha["fuel_name"],
        preco=int(linha["value_cents"]) / 100, referencia=_mes_da_tabela(), fonte=FONTE_TABELAFIPE,
    )


def itens_do_tabelafipe(resposta: dict, campo: str) -> list[ItemDoCatalogo]:
    return [ItemDoCatalogo(item["slug"], item["name"]) for item in resposta.get(campo, [])]


def consultar_tabelafipe(caminho: str) -> dict:
    resposta = baixar(ENDERECO_TABELAFIPE + caminho)
    # A API responde 404 quando a marca não tem nenhum modelo no ano pedido.
    return {} if resposta.status == 404 else json.loads(resposta.texto)


def _linhas_do_codigo_no_tabelafipe(tipo: str, codigo_fipe: str) -> list[dict]:
    validar_tipo(tipo)
    linhas = consultar_tabelafipe(f"/lote?codigos={codigo_fipe}").get("results", [])
    # O lote não pede o tipo: fica só o do tipo pedido, como no Parallelum.
    return [linha for linha in linhas if str(linha.get("url_path", "")).startswith(f"/{tipo}/")]


def _mes_da_tabela() -> str | None:
    # O site escreve "dezembro/2026"; o Parallelum, "dezembro de 2026".
    mes = consultar_tabelafipe("/referencia").get("label")
    return mes.replace("/", " de ") if mes else None


def _tipo_na_api(tipo: str) -> str:
    validar_tipo(tipo)
    return TIPO_NA_API[tipo]


def _consultar(caminho: str):
    token = os.environ.get("VEICULOSBR_FIPE_TOKEN", "")
    cabecalhos = {"X-Subscription-Token": token} if token else None
    resposta = baixar(ENDERECO_DA_API + caminho, cabecalhos)
    if resposta.status == 404:
        return []
    return json.loads(resposta.texto)
