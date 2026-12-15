"""Lê a página de placa pelo texto, não pela marcação HTML.

O site troca a marcação de tempos em tempos (em dezembro de 2026 os rótulos
passaram de <td> para <th>, e a tabela de preços virou lista). As palavras que
ele mostra mudam bem menos, então tudo é achado por elas: a ficha pelos rótulos
("Marca", "Modelo"...), o preço pelo formato do código FIPE (000000-0) e, se a
ficha sumir, o veículo pela frase que começa com a própria placa.
"""

from __future__ import annotations

import re

from .fipe import valor_em_reais
from .placa import placa_para_antiga, placa_para_mercosul
from .semelhanca import palavras_do_nome, semelhanca

# Nome novo no site: acrescentar aqui. Vale o primeiro da lista que aparecer na ficha.
ROTULOS_DO_CAMPO = {
    "marca": ("MARCA",),
    "modelo": ("MODELO",),
    "ano_fabricacao": ("ANO", "ANO FABRICACAO", "ANO DE FABRICACAO"),
    "ano_modelo": ("ANO MODELO", "ANO DO MODELO"),
    "cor": ("COR",),
    "combustivel": ("COMBUSTIVEL",),
    "municipio": ("MUNICIPIO", "CIDADE"),
    "uf": ("UF",),
    "segmento": ("SEGMENTO", "TIPO VEICULO", "TIPO DE VEICULO", "TIPO DO VEICULO"),
    "chassi": ("CHASSI",),
}
# Não são usados, mas precisam ser conhecidos: sem isso, um campo vazio pegaria o rótulo seguinte como valor.
ROTULOS_SEM_USO = ("CILINDRADA", "IMPORTADO", "PESO BRUTO TOTAL", "ESPECIE VEICULO", "PASSAGEIROS")
ROTULOS_CONHECIDOS = {rotulo for rotulos in ROTULOS_DO_CAMPO.values() for rotulo in rotulos} | set(ROTULOS_SEM_USO)
# Quantos textos desconhecidos seguidos a ficha pode ter no meio (um rótulo novo e o valor contam dois).
MAXIMO_DE_TEXTOS_DESCONHECIDOS = 4
ELEMENTOS_SEM_TEXTO_VISIVEL = {"script", "style", "noscript", "select"}

ANO = r"(?:19|20)[0-9]{2}"
CODIGO_FIPE = r"(?<![0-9])[0-9]{6}-[0-9](?![0-9])"
PRECO = r"R\$ ?[0-9][0-9.,]*"
MAXIMO_DE_TEXTOS_ATE_O_PRECO = 4


def textos_da_pagina(pagina) -> list[str]:
    """Os textos visíveis da página, na ordem em que aparecem. "Marca: Honda" vira dois textos."""
    textos = []
    for elemento in pagina.body.traverse(include_text=True) if pagina.body else []:
        if elemento.tag != "-text" or _esta_escondido(elemento):
            continue
        texto = " ".join(elemento.text_content.split())
        antes, _, depois = texto.partition(":")
        if _rotulo(antes) in ROTULOS_CONHECIDOS:
            textos += [antes, depois.strip()]
        else:
            textos.append(texto.lstrip(": "))  # "<b>Marca</b>: Honda" deixa os dois-pontos no valor
    return [texto for texto in textos if palavras_do_nome(texto)]


def ler_ficha(textos: list[str]) -> dict[str, str]:
    """Os campos da ficha do veículo; vazio se a página não tem uma ficha com marca, modelo e ano.

    "Marca" e "Modelo" também aparecem no formulário de busca do site: a ficha
    é a sequência com mais rótulos seguidos de valor.
    """
    rotulos = [_rotulo(texto) for texto in textos]
    maior_sequencia = {}
    for inicio, rotulo in enumerate(rotulos):
        if rotulo in ROTULOS_CONHECIDOS:
            sequencia = _valores_a_partir_de(inicio, textos, rotulos)
            if len(sequencia) > len(maior_sequencia):
                maior_sequencia = sequencia

    campos = {}
    for campo, nomes in ROTULOS_DO_CAMPO.items():
        for nome in nomes:
            if nome in maior_sequencia and campo not in campos:
                campos[campo] = maior_sequencia[nome]
    tem_ano = ano_do_texto(campos.get("ano_fabricacao")) or ano_do_texto(campos.get("ano_modelo"))
    return campos if "marca" in campos and "modelo" in campos and tem_ano else {}


def _valores_a_partir_de(inicio: int, textos: list[str], rotulos: list[str]) -> dict[str, str]:
    valores, rotulos_vistos = {}, set()
    posicao, desconhecidos = inicio, 0
    while posicao < len(textos) and desconhecidos <= MAXIMO_DE_TEXTOS_DESCONHECIDOS:
        rotulo = rotulos[posicao]
        if rotulo in rotulos_vistos:
            break  # rótulo repetido: começou outra parte da página
        if rotulo not in ROTULOS_CONHECIDOS:
            desconhecidos += 1
            posicao += 1
            continue
        rotulos_vistos.add(rotulo)
        desconhecidos = 0
        posicao += 1
        if posicao < len(textos) and rotulos[posicao] not in ROTULOS_CONHECIDOS:
            valores[rotulo] = textos[posicao]
            posicao += 1
    return valores


def ler_resumo_da_placa(placa: str, textos: list[str]) -> dict[str, str]:
    """O plano B, quando a ficha some: "Placa ABC1D23 corresponde a moto Honda BIZ 125 2020 de cor
    Preta registrada em Maceió (AL)". A primeira palavra depois do tipo é tomada como a marca."""
    frase = re.compile(
        rf"placa {placa[:3]}-?{placa[3:]} corresponde a (?:uma? )?(.+?) ({ANO})(?= de cor| registrad| com |[.,]|$)(.*)",
        re.IGNORECASE)
    for texto in textos:
        achado = frase.search(texto)
        if achado is None:
            continue
        palavras = achado[1].split()
        campos = {"ano_fabricacao": achado[2]}
        if tipo_pelo_segmento(palavras[0]) is not None:
            campos["segmento"] = palavras.pop(0)
        if len(palavras) < 2:
            continue
        campos["marca"], campos["modelo"] = palavras[0], " ".join(palavras[1:])
        cor = re.search(r"de cor ([^ .,]+)", achado[3])
        if cor:
            campos["cor"] = cor[1]
        lugar = re.search(r" em ([^()]+) \(([A-Z]{2})\)", achado[3])
        if lugar:
            campos["municipio"], campos["uf"] = lugar[1], lugar[2]
        return campos
    return {}


def ler_codigos_fipe(textos: list[str], marca, modelo) -> list[tuple[str, str, float | None]]:
    """(código, modelo, preço) de cada código FIPE que tem um preço logo depois."""
    posicoes = [posicao for posicao, texto in enumerate(textos) if re.search(CODIGO_FIPE, texto)]
    achados = {}
    fim_do_anterior = -1
    for posicao in posicoes:
        codigo = re.search(CODIGO_FIPE, textos[posicao])[0]
        posicao_do_preco = None
        for seguinte in range(posicao, min(posicao + MAXIMO_DE_TEXTOS_ATE_O_PRECO, len(textos) - 1) + 1):
            if seguinte > posicao and seguinte in posicoes:
                break
            if re.search(PRECO, textos[seguinte]):
                posicao_do_preco = seguinte
                break
        if posicao_do_preco is None:
            continue
        # O nome do modelo já esteve depois do código (tabela) e antes dele (lista).
        entre_codigo_e_preco = textos[posicao + 1:posicao_do_preco]
        antes_do_codigo = textos[max(fim_do_anterior + 1, posicao - MAXIMO_DE_TEXTOS_ATE_O_PRECO):posicao][::-1]
        nome = (_mais_parecido_com_o_modelo(entre_codigo_e_preco, marca, modelo)
                or _mais_parecido_com_o_modelo(antes_do_codigo, marca, modelo) or "")
        fim_do_anterior = posicao_do_preco
        if codigo not in achados:
            achados[codigo] = (codigo, nome, valor_em_reais(re.search(PRECO, textos[posicao_do_preco])[0]))
    return list(achados.values())


def _mais_parecido_com_o_modelo(textos: list[str], marca, modelo) -> str | None:
    """O texto mais parecido com o modelo do veículo; no empate, o primeiro (o mais perto do código)."""
    candidatos = [texto for texto in textos
                  if _rotulo(texto) != _rotulo(marca) and not re.fullmatch(ANO, texto)]
    return max(candidatos, key=lambda texto: semelhanca(modelo, texto), default=None)


def pagina_cita_a_placa(placa: str, html: str) -> bool:
    """A página é mesmo desta placa? Vale também o outro formato (ABC1234 e ABC1C34 são a mesma)."""
    sem_hifen = html.upper().replace("-", "")
    formatos = (placa, placa_para_mercosul(placa), placa_para_antiga(placa))
    return any(formato in sem_hifen for formato in formatos if formato)


def pagina_diz_que_nao_achou(textos: list[str]) -> bool:
    tudo = " ".join(_rotulo(texto) for texto in textos)
    return re.search(r"PLACA( [A-Z]{3} ?[0-9][A-Z0-9][0-9]{2})? NAO ENCONTRADA|"
                     r"NAO FOI ENCONTRADA INFORMACAO PARA A PLACA", tudo) is not None


def ano_do_texto(texto) -> int | None:
    ano = re.search(rf"(?<![0-9]){ANO}(?![0-9])", str(texto or ""))
    return int(ano[0]) if ano else None


# O que o site escreve em "Segmento" (até 2026) e em "Tipo Veiculo" (os tipos do cadastro do Senatran).
TIPO_PELO_SEGMENTO = {
    "AUTO": "carros", "AUTOMOVEL": "carros", "CARRO": "carros",
    "MOTO": "motos", "MOTOCICLETA": "motos", "MOTONETA": "motos", "CICLOMOTOR": "motos",
    "CAMINHAO": "caminhoes", "MICROONIBUS": "caminhoes", "MICRO": "caminhoes",
}


def tipo_pelo_segmento(segmento) -> str | None:
    """carros, motos ou caminhoes; None quando a fonte não diz ou é algo que a FIPE não cobre."""
    palavras = palavras_do_nome(segmento)
    return TIPO_PELO_SEGMENTO.get(palavras[0]) if palavras else None


def _rotulo(texto) -> str:
    return " ".join(palavras_do_nome(texto))


def _esta_escondido(elemento) -> bool:
    acima = elemento.parent
    while acima is not None:
        if acima.tag in ELEMENTOS_SEM_TEXTO_VISIVEL:
            return True
        acima = acima.parent
    return False
