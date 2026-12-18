"""De onde vêm os dados do veículo pela placa. Cada fonte é uma função à parte.

- tabelafipebrasil (padrão): a página pública https://www.tabelafipebrasil.com/placa/<placa>.
  O pacote espera 3 s entre consultas e, se o site recusar (limite de
  consultas), fica 10 minutos sem consultá-lo. A leitura da página está em
  pagina_de_placa.py. A mesma página traz o IPVA estimado em cada estado.
- parallelum (só quando pedida): a busca por placa da API do Parallelum, em
  teste ("Alpha"). A cota é de 5 consultas por mês sem token e 10 com o token
  gratuito (VEICULOSBR_FIPE_TOKEN); o pacote avisa quantas sobraram.

Nenhuma das duas é oficial (nem Senatran, nem Detran, nem FIPE). Placa com o
cadastro errado ou desatualizado na origem vem errada aqui também.
"""

from __future__ import annotations

import json
import os
import re
from dataclasses import asdict, dataclass, field

from selectolax.lexbor import LexborHTMLParser

from .fipe import valor_em_reais
from .pagina_de_placa import (
    ano_do_texto,
    ler_codigos_fipe,
    ler_ficha,
    ler_ipva,
    ler_resumo_da_placa,
    pagina_cita_a_placa,
    pagina_diz_que_nao_achou,
    textos_da_pagina,
)
from .placa import placa_limpar, placa_valida
from .rede import ErroDeConsulta, baixar
from .semelhanca import palavras_do_nome

ENDERECO_TABELAFIPEBRASIL = "https://www.tabelafipebrasil.com/placa/{placa}"
ENDERECO_PARALLELUM_PLACA = "https://fipe.parallelum.com.br/api/v2/plates/{placa}"
FONTE_TABELAFIPEBRASIL = "tabelafipebrasil.com (página pública de placa)"
FONTE_PARALLELUM_PLACA = "Parallelum, busca por placa (fipe.parallelum.com.br)"
TEXTO_PLACA_NAO_ENCONTRADA = "placa não encontrada"
TEXTO_PAGINA_NAO_LIDA = "a página abriu, mas o pacote não conseguiu ler o veículo: o site pode ter mudado"
AVISO_FICHA_PELO_RESUMO = ("A ficha do veículo não foi achada na página: marca, modelo e ano saíram da frase de "
                           "resumo, então confira com mais cuidado.")
CILINDRADA = r"([0-9]{1,2}\.[0-9]{3}|[0-9]{2,5}) ?(?:CC|CM3|CM³)?"
RESPOSTA_SIM_OU_NAO = {"SIM": True, "NAO": False}


@dataclass
class Veiculo:
    """O veículo como a fonte da placa mostrou. Campo que a fonte não mostra fica None.

    segmento é o tipo do cadastro (Motocicleta, Automóvel...); especie, o uso
    (Passageiro, Carga...); cilindrada em cc; peso_bruto_total vem como o site
    escreve, porque ele não diz a unidade.
    """

    placa: str
    fonte: str
    marca: str | None = None
    modelo: str | None = None
    ano_fabricacao: int | None = None
    ano_modelo: int | None = None
    cor: str | None = None
    combustivel: str | None = None
    municipio: str | None = None
    uf: str | None = None
    segmento: str | None = None
    especie: str | None = None
    cilindrada: int | None = None
    passageiros: int | None = None
    peso_bruto_total: str | None = None
    importado: bool | None = None
    final_do_chassi: str | None = None

    def para_dict(self) -> dict:
        return asdict(self)


@dataclass
class FipeDaFonte:
    codigo_fipe: str
    modelo: str
    preco: float | None


@dataclass
class IpvaNoEstado:
    """O IPVA do veículo num estado, como a página da placa mostrou: valor_venal vezes aliquota (em %).

    É estimativa: isenção (por idade, PcD, táxi...) e desconto à vista não entram. estado_da_placa diz
    se é o estado onde o veículo está registrado, o único que vale para ele.
    """

    ano: int
    uf: str
    estado: str
    valor_venal: float | None
    aliquota: float | None
    valor_ipva: float | None
    estado_da_placa: bool
    fonte: str

    def para_dict(self) -> dict:
        return asdict(self)


@dataclass
class ConsultaDePlaca:
    veiculo: Veiculo | None
    fipe: list[FipeDaFonte] = field(default_factory=list)
    avisos: list[str] = field(default_factory=list)
    falhas: list[str] = field(default_factory=list)
    ipva: list[IpvaNoEstado] = field(default_factory=list)


def consultar_tabelafipebrasil(placa) -> ConsultaDePlaca | None:
    placa = placa_limpar(placa)
    resposta = baixar(ENDERECO_TABELAFIPEBRASIL.format(placa=placa))
    if resposta.status == 404:
        return None
    return ler_pagina_tabelafipebrasil(placa, resposta.texto)


def ler_pagina_tabelafipebrasil(placa: str, html: str) -> ConsultaDePlaca | None:
    """None quando a página diz que não achou a placa. Página que abriu e não deu para ler é
    ErroDeConsulta: o site mudou, e isso não é o mesmo que a placa não existir."""
    pagina = LexborHTMLParser(html)
    textos = textos_da_pagina(pagina)
    avisos = []
    campos = ler_ficha(textos)
    if not campos:
        resumos = [elemento.attributes.get("content") or "" for elemento in pagina.css("meta[content]")]
        campos = ler_resumo_da_placa(placa, resumos + textos)
        avisos.append(AVISO_FICHA_PELO_RESUMO)
    if not campos and pagina_diz_que_nao_achou(textos):
        return None
    if not campos or not pagina_cita_a_placa(placa, html):
        raise ErroDeConsulta(TEXTO_PAGINA_NAO_LIDA)

    veiculo = Veiculo(
        placa=placa,
        fonte=FONTE_TABELAFIPEBRASIL,
        marca=campos.get("marca"),
        modelo=campos.get("modelo"),
        ano_fabricacao=ano_do_texto(campos.get("ano_fabricacao")),
        ano_modelo=ano_do_texto(campos.get("ano_modelo")),
        cor=campos.get("cor"),
        combustivel=campos.get("combustivel"),
        municipio=campos.get("municipio"),
        uf=campos.get("uf"),
        segmento=campos.get("segmento"),
        especie=campos.get("especie"),
        cilindrada=_cilindrada(campos.get("cilindrada")),
        passageiros=_passageiros(campos.get("passageiros")),
        peso_bruto_total=campos.get("peso_bruto_total"),
        importado=_importado(campos.get("importado")),
        final_do_chassi=_final_do_chassi(campos.get("chassi")),
    )
    fipe = [FipeDaFonte(codigo, modelo, preco)
            for codigo, modelo, preco in ler_codigos_fipe(textos, veiculo.marca, veiculo.modelo)]
    uf_da_placa = (veiculo.uf or "").upper()
    ipva = [IpvaNoEstado(ano, uf, estado, valor_venal, aliquota, valor_ipva,
                         estado_da_placa=uf == uf_da_placa, fonte=FONTE_TABELAFIPEBRASIL)
            for ano, uf, estado, valor_venal, aliquota, valor_ipva in ler_ipva(textos)]
    return ConsultaDePlaca(veiculo, fipe, avisos, ipva=ipva)


def consultar_parallelum(placa) -> ConsultaDePlaca | None:
    placa = placa_limpar(placa)
    token = os.environ.get("VEICULOSBR_FIPE_TOKEN", "")
    cabecalhos = {"X-Subscription-Token": token} if token else None
    resposta = baixar(ENDERECO_PARALLELUM_PLACA.format(placa=placa), cabecalhos)
    consulta = None if resposta.status == 404 else ler_resposta_parallelum(placa, resposta.texto)

    restantes = {nome.lower(): valor for nome, valor in resposta.cabecalhos.items()}.get(
        "x-plate-quota-remaining")
    if restantes is not None:
        if consulta is None:
            consulta = ConsultaDePlaca(veiculo=None)
        consulta.avisos.append(f"Parallelum: restam {restantes} consultas de placa neste mês.")
    return consulta


def ler_resposta_parallelum(placa: str, texto_json: str) -> ConsultaDePlaca | None:
    dados = json.loads(texto_json)
    if not dados.get("brand") and not dados.get("model"):
        return None
    veiculo = Veiculo(
        placa=placa,
        fonte=FONTE_PARALLELUM_PLACA,
        marca=dados.get("brand") or None,
        modelo=dados.get("model") or None,
        # A API devolve um ano só: o de fabricação, conferido contra o tabelafipebrasil.
        ano_fabricacao=_numero_inteiro(dados.get("year")),
        cor=dados.get("color") or None,
        combustivel=dados.get("fuel") or None,
        municipio=dados.get("city") or None,
        uf=dados.get("state") or None,
        segmento=dados.get("segment") or None,
        importado=dados.get("imported") if isinstance(dados.get("imported"), bool) else None,
        final_do_chassi=_final_do_chassi(dados.get("chassis")),
    )
    fipe = [FipeDaFonte(item["codeFipe"], item["model"], valor_em_reais(item["price"]))
            for item in dados.get("fipePrices") or []]
    return ConsultaDePlaca(veiculo, fipe)


FONTES_DE_PLACA = {
    "tabelafipebrasil": consultar_tabelafipebrasil,
    "parallelum": consultar_parallelum,
}
# A Parallelum só entra quando pedida: a cota de placa dela é de poucas consultas por mês.
FONTES_PADRAO = ("tabelafipebrasil",)


def placa_consultar(placa, fontes=FONTES_PADRAO) -> ConsultaDePlaca:
    """Tenta as fontes na ordem e para na primeira que achar a placa. Sem
    nenhuma, veiculo fica None; falhas diz o que deu errado em cada fonte."""
    if not placa_valida(placa):
        raise ValueError(f"Placa inválida: {placa!r}")
    if isinstance(fontes, str):
        fontes = (fontes,)
    avisos, falhas = [], []
    for nome_da_fonte in fontes:
        if nome_da_fonte not in FONTES_DE_PLACA:
            raise ValueError(f"Fonte desconhecida: {nome_da_fonte!r} (use {', '.join(FONTES_DE_PLACA)})")
        try:
            consulta = FONTES_DE_PLACA[nome_da_fonte](placa)
        except ErroDeConsulta as erro:
            falhas.append(f"{nome_da_fonte}: {erro}")
            continue
        if consulta is not None:
            avisos.extend(consulta.avisos)
        if consulta is not None and consulta.veiculo is not None:
            consulta.avisos, consulta.falhas = avisos, falhas
            return consulta
        falhas.append(f"{nome_da_fonte}: {TEXTO_PLACA_NAO_ENCONTRADA}")
    return ConsultaDePlaca(veiculo=None, avisos=avisos, falhas=falhas)


def _numero_inteiro(texto) -> int | None:
    numeros = re.sub(r"[^0-9]", "", str(texto or ""))
    return int(numeros) if numeros else None


def _cilindrada(texto) -> int | None:
    """Em cc: "162 cc" vira 162 e "1.598 cc" vira 1598. Em litros ("1.6") fica None: a conta seria aproximada."""
    achado = re.fullmatch(CILINDRADA, str(texto or "").strip(), re.IGNORECASE)
    return int(achado[1].replace(".", "")) if achado else None


def _passageiros(texto) -> int | None:
    texto = str(texto or "").strip()
    return int(texto) if re.fullmatch(r"[0-9]{1,3}", texto) else None


def _importado(texto) -> bool | None:
    return RESPOSTA_SIM_OU_NAO.get(" ".join(palavras_do_nome(texto)))


def _final_do_chassi(texto) -> str | None:
    final = re.sub(r"[^A-Z0-9]", "", str(texto or "").upper())
    return final or None
