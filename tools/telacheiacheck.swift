//
//  tools/telacheiacheck.swift — self-check da detecção de tela cheia.
//  NÃO faz parte do alvo do app.
//
//  Cobre a decisão pura (`TelaCheia.cheias`): da resposta do gerenciador de
//  Spaces para o conjunto de displays. As respostas abaixo têm o formato
//  capturado no macOS 27 com Chrome em tela cheia na tela com notch — o caso
//  em que a detecção pela lista de janelas deixava o notch por cima do vídeo.
//
//  Rodar:
//  xcrun swiftc -parse-as-library -swift-version 5 \
//    Knobler/TelaCheia.swift tools/telacheiacheck.swift \
//    -o /tmp/telacheiacheck && /tmp/telacheiacheck
//

import AppKit

@main
struct TelaCheiaCheck {
    static let externo = "04F37D34-57A2-421B-B82B-73FE9BEF1885"
    static let embutido = "37D8832A-2D66-02CA-B9F7-8F30A301B230"
    static let telas: [String: CGDirectDisplayID] = [externo: 2, embutido: 1]

    static func display(_ id: String, tipo: Int) -> [String: Any] {
        ["Display Identifier": id,
         "Current Space": ["ManagedSpaceID": 141, "type": tipo, "uuid": "x"] as [String: Any],
         "Spaces": [] as [Any]]
    }

    static func main() {
        testNinguemEmTelaCheia()
        testSoATelaEmTelaCheiaEntra()
        testAsDuasEmTelaCheia()
        testSpaceUnicoApagaTodas()
        testSpaceUnicoNormalNaoEsconde()
        testDisplayDesconhecidoEhIgnorado()
        testFormatoDesconhecidoDevolveNil()
        print("telacheiacheck: ok")
    }

    static func testNinguemEmTelaCheia() {
        let r = TelaCheia.cheias(espacos: [display(externo, tipo: 0), display(embutido, tipo: 0)],
                                 telas: telas)
        precondition(r == [])
    }

    static func testSoATelaEmTelaCheiaEntra() {
        let r = TelaCheia.cheias(espacos: [display(externo, tipo: 0), display(embutido, tipo: 4)],
                                 telas: telas)
        precondition(r == [1])
    }

    static func testAsDuasEmTelaCheia() {
        let r = TelaCheia.cheias(espacos: [display(externo, tipo: 4), display(embutido, tipo: 4)],
                                 telas: telas)
        precondition(r == [1, 2])
    }

    /// "Monitores usam Spaces separados" desligado: uma entrada só, e a tela
    /// cheia de uma tela apaga as outras.
    static func testSpaceUnicoApagaTodas() {
        let r = TelaCheia.cheias(espacos: [display(TelaCheia.displayUnico, tipo: 4)], telas: telas)
        precondition(r == [1, 2])
    }

    static func testSpaceUnicoNormalNaoEsconde() {
        let r = TelaCheia.cheias(espacos: [display(TelaCheia.displayUnico, tipo: 0)], telas: telas)
        precondition(r == [])
    }

    /// Display que o sistema lista e o AppKit não (acabou de desconectar).
    static func testDisplayDesconhecidoEhIgnorado() {
        let r = TelaCheia.cheias(espacos: [display("OUTRO", tipo: 4), display(embutido, tipo: 0)],
                                 telas: telas)
        precondition(r == [])
    }

    /// Resposta fora do formato não vira "ninguém em tela cheia": devolve nil
    /// pra quem chama cair na reserva.
    static func testFormatoDesconhecidoDevolveNil() {
        precondition(TelaCheia.cheias(espacos: [], telas: telas) == nil)
        precondition(TelaCheia.cheias(espacos: [["Display Identifier": embutido]], telas: telas) == nil)
        let semTipo: [String: Any] = ["Display Identifier": embutido,
                                      "Current Space": ["ManagedSpaceID": 1] as [String: Any]]
        precondition(TelaCheia.cheias(espacos: [semTipo], telas: telas) == nil)
    }
}
