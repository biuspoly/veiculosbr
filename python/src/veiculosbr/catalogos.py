"""Os dois catálogos FIPE que a busca pela placa pode usar, com as mesmas perguntas.

- "parallelum" (o primeiro) e "tabelafipe" (a reserva, para quando o primeiro
  falhar): as duas fontes de fipe.py, onde estão descritas.

A nota de semelhança é sempre a do pacote (semelhanca.py), não a do site: assim
os dois catálogos dão os mesmos candidatos.
"""

from __future__ import annotations

from dataclasses import dataclass

from .fipe import (
    FONTES_DO_CATALOGO,
    ItemDoCatalogo,
    PrecoFipe,
    codigo_do_combustivel,
    consultar_tabelafipe,
    fipe_anos,
    fipe_anos_da_marca,
    fipe_marcas,
    fipe_modelos,
    fipe_modelos_do_ano,
    fipe_preco,
    fipe_preco_do_modelo,
    itens_do_tabelafipe,
    preco_da_linha,
)

CATALOGOS = FONTES_DO_CATALOGO
# O tabelafipebrasil não é consultado de novo: é o preço que a página da placa já mostrou.
PAGINA_DA_PLACA = "tabelafipebrasil"
CATALOGOS_PELA_PLACA = (*CATALOGOS, PAGINA_DA_PLACA)


@dataclass
class ModeloDoAno:
    codigo: str
    nome: str
    codigo_do_ano: str  # no Parallelum traz o combustível (2018-3); no tabelafipe, só o ano


def validar_catalogos(catalogos, aceitos=CATALOGOS) -> list[str]:
    catalogos = [catalogos] if isinstance(catalogos, str) else list(catalogos)
    if not catalogos:
        raise ValueError(f"Informe ao menos um catálogo: {', '.join(aceitos)}")
    for catalogo in catalogos:
        if catalogo not in aceitos:
            raise ValueError(f"Catálogo desconhecido: {catalogo} (use {', '.join(aceitos)})")
    return catalogos


def marcas_do_catalogo(catalogo: str, tipo: str) -> list[ItemDoCatalogo]:
    return fipe_marcas(tipo, fonte=catalogo)


def modelos_do_catalogo(catalogo: str, tipo: str, marca: str) -> list[ItemDoCatalogo]:
    return fipe_modelos(tipo, marca, fonte=catalogo)


def modelos_do_ano_no_catalogo(catalogo: str, tipo: str, marca: str, ano_modelo: int,
                               combustivel) -> list[ModeloDoAno]:
    if catalogo == "parallelum":
        return [ModeloDoAno(modelo.codigo, modelo.nome, codigo_do_ano)
                for codigo_do_ano in _codigos_de_ano_da_marca(tipo, marca, ano_modelo, combustivel)
                for modelo in fipe_modelos_do_ano(tipo, marca, codigo_do_ano)]
    resposta = consultar_tabelafipe(f"/{tipo}/{marca}/modelos?ano={ano_modelo}")
    return [ModeloDoAno(modelo.codigo, modelo.nome, str(ano_modelo))
            for modelo in itens_do_tabelafipe(resposta, "models")]


def preco_do_modelo_no_catalogo(catalogo: str, tipo: str, marca: str, modelo: ModeloDoAno,
                                combustivel) -> PrecoFipe | None:
    if catalogo == "parallelum":
        return fipe_preco_do_modelo(tipo, marca, modelo.codigo, modelo.codigo_do_ano)
    resposta = consultar_tabelafipe(f"/{tipo}/{marca}/{modelo.codigo}/anos")
    return _preco_do_ano(resposta.get("years", []), modelo.codigo_do_ano, combustivel)


def preco_do_codigo_no_catalogo(catalogo: str, tipo: str, codigo_fipe: str, ano_modelo: int,
                                combustivel) -> PrecoFipe | None:
    if catalogo == "parallelum":
        return _preco_do_codigo_no_parallelum(tipo, codigo_fipe, ano_modelo, combustivel)
    resposta = consultar_tabelafipe(f"/lote?codigos={codigo_fipe}")
    return _preco_do_ano(resposta.get("results", []), ano_modelo, combustivel)


def _preco_do_codigo_no_parallelum(tipo, codigo_fipe, ano_modelo, combustivel) -> PrecoFipe | None:
    codigo_combustivel = codigo_do_combustivel(combustivel)
    anos_do_codigo = [item.codigo for item in fipe_anos(tipo, codigo_fipe)
                      if item.codigo.split("-")[0] == str(ano_modelo)]
    if codigo_combustivel and f"{ano_modelo}-{codigo_combustivel}" in anos_do_codigo:
        anos_do_codigo = [f"{ano_modelo}-{codigo_combustivel}"]
    for codigo_do_ano in anos_do_codigo:
        precos = fipe_preco(tipo, codigo_fipe, codigo_do_ano)
        if precos:
            return precos[0]
    return None


def _codigos_de_ano_da_marca(tipo, codigo_da_marca, ano_modelo, combustivel) -> list[str]:
    do_ano = [item.codigo for item in fipe_anos_da_marca(tipo, codigo_da_marca)
              if item.codigo.split("-")[0] == str(ano_modelo)]
    codigo_combustivel = codigo_do_combustivel(combustivel)
    do_combustivel = [codigo for codigo in do_ano if codigo.endswith(f"-{codigo_combustivel}")]
    # Combustível que não bate com nenhum ano da marca: melhor procurar em todos do que em nenhum.
    return do_combustivel or do_ano


def _preco_do_ano(linhas: list[dict], ano_modelo, combustivel) -> PrecoFipe | None:
    """A linha daquele ano; com mais de um combustível no ano, a do combustível do veículo."""
    do_ano = [linha for linha in linhas
              if str(linha["model_year"]) == str(ano_modelo) and linha["value_cents"] is not None]
    codigo_combustivel = codigo_do_combustivel(combustivel)
    do_combustivel = [linha for linha in do_ano
                      if codigo_combustivel and codigo_do_combustivel(linha["fuel_name"]) == codigo_combustivel]
    escolhidas = do_combustivel or do_ano
    return preco_da_linha(escolhidas[0]) if escolhidas else None
