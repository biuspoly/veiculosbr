"""Preço FIPE a partir da placa, com TODOS os candidatos quando houver dúvida.

O caminho:
1. a placa vai às fontes (fontes_placa.py) e volta o veículo: marca, modelo,
   ano e, às vezes, os códigos FIPE que a fonte achou;
2. com conferir=True, cada código da fonte é procurado no catálogo FIPE no
   ano-modelo do veículo (o preço do catálogo vem com o mês de referência);
3. se a fonte não trouxe nenhum código, o pacote procura no catálogo os modelos
   da mesma marca e ano com nome parecido (semelhanca.py) e devolve todos.

Sem o ano-modelo (só o de fabricação), procura nos dois anos possíveis: o carro
fabricado em 2017 pode ser modelo 2017 ou 2018. Sem o tipo (carro, moto ou
caminhão), escolhe o tipo em que a marca e o modelo mais se parecem.

O nome do modelo no cadastro da placa raramente é igual ao da FIPE. Por isso
todo resultado diz de onde veio, a confiança e o aviso: pode estar errado.
"""

from __future__ import annotations

from dataclasses import asdict, dataclass, field

from .catalogos import (
    CATALOGOS,
    CATALOGOS_PELA_PLACA,
    PAGINA_DA_PLACA,
    marcas_do_catalogo,
    modelos_do_ano_no_catalogo,
    modelos_do_catalogo,
    preco_do_codigo_no_catalogo,
    preco_do_modelo_no_catalogo,
    validar_catalogos,
)
from .fipe import TIPO_NA_API, codigo_do_combustivel
from .fontes_placa import (
    FONTE_TABELAFIPEBRASIL,
    FONTES_PADRAO,
    TEXTO_PAGINA_NAO_LIDA,
    TEXTO_PLACA_NAO_ENCONTRADA,
    IpvaNoEstado,
    Veiculo,
    placa_consultar,
)
from .pagina_de_placa import tipo_pelo_segmento
from .placa import placa_limpar
from .rede import ErroDeConsulta
from .semelhanca import palavras_do_nome, semelhanca

AVISO_GERAL = ("Valor estimado a partir da placa: a identificação do modelo pode estar errada. "
               "Confira marca, modelo e ano-modelo antes de usar.")
SEMELHANCA_MINIMA_DA_MARCA = 0.6
# O cadastro da placa e a FIPE descrevem cabine, tração e portas de jeitos diferentes, então
# a nota de quem é o certo pode ser baixa: valem todos os que ficam perto do melhor.
SEMELHANCA_MINIMA_DO_MODELO = 0.3
DISTANCIA_MAXIMA_ATE_O_MELHOR = 0.15
MAXIMO_DE_CANDIDATOS = 10
ORIGEM_BUSCA_NO_CATALOGO = {
    "parallelum": "busca por semelhança no catálogo FIPE",
    "tabelafipe": "busca por semelhança no catálogo FIPE (dados via tabelafipe.info)",
}
AVISO_PRECO_SEM_CONFERIR = "O preço é o que a fonte da placa mostrou, sem conferir em outro catálogo FIPE."
AVISO_SEM_PRECO = "A fonte da placa não mostrou o código FIPE, e nenhum outro catálogo de preço respondeu."
AVISO_TABELAFIPE = ("Preços do catálogo: dados via tabelafipe.info (Tabela FIPE), um site independente, "
                    "sem ligação com a FIPE.")
AVISO_IPVA = ("IPVA estimado pelo tabelafipebrasil.com (valor venal vezes a alíquota de cada estado): "
              "isenção e desconto não entram, e vale só o do estado onde o veículo está registrado.")
# Na FIPE, estes podem estar em carros (Hilux) ou em caminhões (Daily): quem decide é o catálogo.
SEGMENTOS_QUE_NAO_DIZEM_O_TIPO = ("CAMINHONETE", "CAMIONETA", "UTILITARIO")


@dataclass
class CandidatoFipe:
    codigo_fipe: str
    modelo_fipe: str
    ano_modelo: int | None
    combustivel: str | None
    preco: float | None
    referencia: str | None
    semelhanca: float
    confianca: str            # alta, media ou baixa
    origem: str               # quem indicou este código
    conferido_no_catalogo: bool | None  # None: veio do próprio catálogo

    def para_dict(self) -> dict:
        return asdict(self)


@dataclass
class ResultadoFipePorPlaca:
    placa: str
    veiculo: Veiculo | None
    candidatos: list[CandidatoFipe] = field(default_factory=list)
    ipva: list[IpvaNoEstado] = field(default_factory=list)
    avisos: list[str] = field(default_factory=list)
    falhas: list[str] = field(default_factory=list)


def fipe_por_placa(placa, fontes=FONTES_PADRAO, conferir: bool = True,
                   maximo_candidatos: int = MAXIMO_DE_CANDIDATOS,
                   catalogo_preco=CATALOGOS_PELA_PLACA) -> ResultadoFipePorPlaca:
    """fontes: os sites que pesquisam a placa. catalogo_preco: de onde vem o preço, na ordem em que são
    tentados: "parallelum", "tabelafipe" e "tabelafipebrasil" (o preço que a página da placa mostrou).

    O resultado traz também o IPVA estimado em cada estado (ipva), quando a página do tabelafipebrasil
    mostra: o IPVA não muda com a placa, e sim com o modelo, o ano e o estado do registro."""
    catalogos = validar_catalogos(catalogo_preco, CATALOGOS_PELA_PLACA)
    consulta = placa_consultar(placa, fontes)
    resultado = ResultadoFipePorPlaca(placa=placa_limpar(placa), veiculo=consulta.veiculo,
                                      ipva=list(consulta.ipva), avisos=list(consulta.avisos),
                                      falhas=list(consulta.falhas))
    if consulta.veiculo is None:
        resultado.avisos.append(_aviso_sem_veiculo(consulta.falhas))
        return resultado

    veiculo = consulta.veiculo
    resultado.avisos.insert(0, AVISO_GERAL)

    anos_modelo = _anos_modelo_possiveis(veiculo)
    if veiculo.ano_modelo is None and anos_modelo:
        resultado.avisos.append(f"A fonte não informou o ano-modelo: procurado em {anos_modelo[0]} e "
                                f"{anos_modelo[1]}, os dois possíveis para o ano de fabricação.")

    algum_respondeu = False
    for catalogo in catalogos:
        if catalogo == PAGINA_DA_PLACA:
            if consulta.fipe and veiculo.fonte == FONTE_TABELAFIPEBRASIL:
                break
            continue
        try:
            candidatos, avisos = _procurar_no_catalogo(consulta, anos_modelo, conferir, maximo_candidatos, catalogo)
        except ErroDeConsulta as erro:
            resultado.falhas.append(f"catálogo FIPE: {erro}")
            continue
        resultado.candidatos = candidatos
        resultado.avisos += avisos
        algum_respondeu = True
        break

    # Nenhum catálogo respondeu (ou a vez é da página): o preço que a fonte da placa já mostrou não se perde.
    if not algum_respondeu and consulta.fipe:
        resultado.candidatos = _candidatos_da_fonte(consulta, None, anos_modelo, False, None, [])
        resultado.avisos.append(AVISO_PRECO_SEM_CONFERIR)
    elif not algum_respondeu:
        resultado.avisos.append(AVISO_SEM_PRECO)

    if len(resultado.candidatos) > 1:
        resultado.avisos.append(f"{len(resultado.candidatos)} preços da FIPE podem ser deste veículo: "
                                "todos estão na lista.")
    resultado.avisos += _avisos_do_ipva(resultado.ipva, veiculo.uf)
    return resultado


def _avisos_do_ipva(ipva: list[IpvaNoEstado], uf_da_placa) -> list[str]:
    if not ipva:
        return []
    avisos = [AVISO_IPVA]
    if uf_da_placa and not any(linha.estado_da_placa for linha in ipva):
        avisos.append(f"A página não mostra o IPVA do estado da placa ({uf_da_placa}), só o dos outros estados.")
    return avisos


def _procurar_no_catalogo(consulta, anos_modelo, conferir, maximo_candidatos,
                          catalogo) -> tuple[list[CandidatoFipe], list[str]]:
    veiculo = consulta.veiculo
    avisos = []
    tipo = _tipo_do_veiculo(veiculo, catalogo, avisos)
    if tipo is None:
        return [], avisos
    if consulta.fipe:
        candidatos = _candidatos_da_fonte(consulta, tipo, anos_modelo, conferir, catalogo, avisos)
    else:
        candidatos = []
        for ano_modelo in anos_modelo:
            candidatos += _candidatos_do_catalogo(catalogo, tipo, veiculo.marca, veiculo.modelo, ano_modelo,
                                                  veiculo.combustivel, maximo_candidatos,
                                                  SEMELHANCA_MINIMA_DO_MODELO)
        if not candidatos:
            avisos.append("Nenhum modelo parecido na tabela FIPE para esta marca e ano.")
    if catalogo == "tabelafipe" and any(candidato.referencia for candidato in candidatos):
        avisos.append(AVISO_TABELAFIPE)
    return candidatos, avisos


def _aviso_sem_veiculo(falhas: list[str]) -> str:
    # Só é "não encontrada" quando alguma fonte respondeu dizendo isso; site que recusou não respondeu nada.
    if any(falha.endswith(TEXTO_PLACA_NAO_ENCONTRADA) for falha in falhas):
        return "Placa não encontrada nas fontes que responderam."
    if any(falha.endswith(TEXTO_PAGINA_NAO_LIDA) for falha in falhas):
        return ("A fonte respondeu, mas o pacote não conseguiu ler a página (o site pode ter mudado): "
                "isso não quer dizer que a placa não exista. Procure uma versão nova do pacote.")
    return ("Nenhuma fonte respondeu agora, então a placa nem chegou a ser consultada: "
            "veja as falhas e tente mais tarde.")


def fipe_candidatos(tipo: str, marca, modelo, ano_modelo: int | None, combustivel=None,
                    maximo_candidatos: int = MAXIMO_DE_CANDIDATOS,
                    semelhanca_minima: float = SEMELHANCA_MINIMA_DO_MODELO,
                    catalogo_preco=CATALOGOS) -> list[CandidatoFipe]:
    """Os modelos do catálogo FIPE parecidos com marca + modelo, no ano-modelo pedido.

    catalogo_preco: "parallelum" e/ou "tabelafipe", na ordem; o segundo só entra se o primeiro falhar.
    """
    catalogos = validar_catalogos(catalogo_preco)
    for catalogo in catalogos:
        try:
            return _candidatos_do_catalogo(catalogo, tipo, marca, modelo, ano_modelo, combustivel,
                                           maximo_candidatos, semelhanca_minima)
        except ErroDeConsulta:
            if catalogo == catalogos[-1]:
                raise
    return []


def _candidatos_do_catalogo(catalogo, tipo, marca, modelo, ano_modelo, combustivel,
                            maximo_candidatos, semelhanca_minima) -> list[CandidatoFipe]:
    if ano_modelo is None:
        return []
    codigo_da_marca = _codigo_da_marca(catalogo, tipo, marca)
    if codigo_da_marca is None:
        return []

    parecidos = []
    for modelo_fipe in modelos_do_ano_no_catalogo(catalogo, tipo, codigo_da_marca, ano_modelo, combustivel):
        nota = semelhanca(modelo, modelo_fipe.nome)
        if nota >= semelhanca_minima:
            parecidos.append((nota, modelo_fipe))
    parecidos.sort(key=lambda parecido: (-parecido[0], parecido[1].nome))
    if parecidos:
        nota_do_melhor = parecidos[0][0]
        parecidos = [parecido for parecido in parecidos
                     if parecido[0] >= nota_do_melhor - DISTANCIA_MAXIMA_ATE_O_MELHOR]

    candidatos = []
    for nota, modelo_fipe in parecidos[:maximo_candidatos]:
        preco = preco_do_modelo_no_catalogo(catalogo, tipo, codigo_da_marca, modelo_fipe, combustivel)
        if preco is None:
            continue
        candidatos.append(CandidatoFipe(
            codigo_fipe=preco.codigo_fipe, modelo_fipe=preco.modelo, ano_modelo=preco.ano_modelo,
            combustivel=preco.combustivel, preco=preco.preco, referencia=preco.referencia,
            semelhanca=nota, confianca="baixa", origem=ORIGEM_BUSCA_NO_CATALOGO[catalogo],
            conferido_no_catalogo=None,
        ))
    return _so_do_combustivel(candidatos, combustivel)


def _so_do_combustivel(candidatos: list[CandidatoFipe], combustivel) -> list[CandidatoFipe]:
    # O Parallelum já separa os modelos pelo combustível; o tabelafipe.info só diz o combustível junto do preço.
    codigo_combustivel = codigo_do_combustivel(combustivel)
    do_combustivel = [candidato for candidato in candidatos
                      if codigo_combustivel and codigo_do_combustivel(candidato.combustivel) == codigo_combustivel]
    return do_combustivel or candidatos


def _anos_modelo_possiveis(veiculo: Veiculo) -> list[int]:
    if veiculo.ano_modelo is not None:
        return [veiculo.ano_modelo]
    if veiculo.ano_fabricacao is not None:
        return [veiculo.ano_fabricacao, veiculo.ano_fabricacao + 1]
    return []


def _tipo_do_veiculo(veiculo: Veiculo, catalogo: str, avisos: list[str]) -> str | None:
    tipo = tipo_pelo_segmento(veiculo.segmento)
    if tipo is not None:
        return tipo
    palavras_do_segmento = palavras_do_nome(veiculo.segmento)
    if palavras_do_segmento and palavras_do_segmento[0] not in SEGMENTOS_QUE_NAO_DIZEM_O_TIPO:
        avisos.append(f"A tabela FIPE não cobre este tipo de veículo ({veiculo.segmento}).")
        return None

    tipo, nota = _tipo_pelo_catalogo(catalogo, veiculo.marca, veiculo.modelo)
    if tipo is None:
        avisos.append("A fonte não disse se é carro, moto ou caminhão, e a marca e o modelo não aparecem "
                      "na tabela FIPE de nenhum dos três.")
        return None
    avisos.append("A fonte não disse se é carro, moto ou caminhão: pela marca e pelo modelo, parece "
                  f"{tipo} (semelhança {nota}).")
    return tipo


def _tipo_pelo_catalogo(catalogo, marca, modelo) -> tuple[str | None, float]:
    melhor_tipo, melhor_nota = None, 0.0
    for tipo in TIPO_NA_API:
        codigo_da_marca = _codigo_da_marca(catalogo, tipo, marca)
        if codigo_da_marca is None:
            continue
        nota = max((semelhanca(modelo, modelo_fipe.nome)
                    for modelo_fipe in modelos_do_catalogo(catalogo, tipo, codigo_da_marca)), default=0.0)
        if nota > melhor_nota:
            melhor_tipo, melhor_nota = tipo, nota
    if melhor_nota < SEMELHANCA_MINIMA_DO_MODELO:
        return None, melhor_nota
    return melhor_tipo, melhor_nota


def _candidatos_da_fonte(consulta, tipo, anos_modelo, conferir, catalogo, avisos) -> list[CandidatoFipe]:
    veiculo = consulta.veiculo
    confianca_da_fonte = "alta" if len(consulta.fipe) == 1 and len(anos_modelo) == 1 else "media"
    # Sem conferir, os dois anos possíveis dariam o mesmo preço da fonte duas vezes: fica um só.
    anos_a_conferir = anos_modelo if conferir and anos_modelo else [veiculo.ano_modelo]
    candidatos = []
    for fipe_da_fonte in consulta.fipe:
        for ano_modelo in anos_a_conferir:
            candidato = CandidatoFipe(
                codigo_fipe=fipe_da_fonte.codigo_fipe, modelo_fipe=fipe_da_fonte.modelo,
                ano_modelo=ano_modelo, combustivel=veiculo.combustivel, preco=fipe_da_fonte.preco,
                referencia=None, semelhanca=semelhanca(veiculo.modelo, fipe_da_fonte.modelo),
                confianca=confianca_da_fonte, origem=veiculo.fonte, conferido_no_catalogo=False,
            )
            if conferir and ano_modelo is not None:
                preco_no_catalogo = preco_do_codigo_no_catalogo(catalogo, tipo, fipe_da_fonte.codigo_fipe,
                                                                ano_modelo, veiculo.combustivel)
                if preco_no_catalogo is not None:
                    candidato.preco = preco_no_catalogo.preco
                    candidato.referencia = preco_no_catalogo.referencia
                    candidato.combustivel = preco_no_catalogo.combustivel
                    candidato.conferido_no_catalogo = True
                elif len(anos_a_conferir) == 1:
                    avisos.append(f"O código {fipe_da_fonte.codigo_fipe} não tem o ano-modelo "
                                  f"{ano_modelo} no catálogo FIPE: o preço é o que a fonte mostrou.")
                else:
                    continue  # dos dois anos possíveis, este não existe para o código
            if not candidato.conferido_no_catalogo and candidato.confianca == "alta":
                candidato.confianca = "media"
            candidatos.append(candidato)
    candidatos.sort(key=lambda candidato: (-candidato.semelhanca, candidato.codigo_fipe,
                                           candidato.ano_modelo or 0))
    return candidatos


def _codigo_da_marca(catalogo, tipo, marca) -> str | None:
    melhor_nota, melhor_codigo = 0.0, None
    for marca_fipe in marcas_do_catalogo(catalogo, tipo):
        nota = semelhanca(marca, marca_fipe.nome)
        if nota > melhor_nota:
            melhor_nota, melhor_codigo = nota, marca_fipe.codigo
    return melhor_codigo if melhor_nota >= SEMELHANCA_MINIMA_DA_MARCA else None
