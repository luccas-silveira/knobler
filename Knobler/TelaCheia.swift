//
//  TelaCheia.swift — quais displays estão num Space de tela cheia agora.
//
//  A fonte é o gerenciador de Spaces do sistema: cada display informa o Space
//  que está mostrando e o tipo dele. Tela cheia (e Split View) é um tipo
//  próprio, então não há o que adivinhar pela geometria das janelas.
//
//  A adivinhação pela lista de janelas, que era a única fonte até a 0.38.0,
//  ficou como reserva. Ela errava na tela com notch: janela maximizada e
//  janela em tela cheia têm o mesmo retângulo, e o desempate era "a barra de
//  menus sumiu da tela" — só que o Space de tela cheia mantém a própria janela
//  `Menubar` listada como visível (preta, alpha 1), então o desempate dizia
//  "não é tela cheia" e o notch ficava por cima do vídeo.
//

import AppKit

enum TelaCheia {
    /// Tipo que o sistema dá ao Space de tela cheia. Split View usa o mesmo.
    static let tipoTelaCheia = 4

    /// Identificador que o sistema usa quando "Monitores usam Spaces
    /// separados" está desligado: um Space só, estendido por todas as telas.
    static let displayUnico = "Main"

    /// Displays mostrando um Space de tela cheia agora.
    static func displays() -> Set<CGDirectDisplayID> {
        var telas: [String: CGDirectDisplayID] = [:]
        for screen in NSScreen.screens {
            let id = displayID(of: screen)
            if let uuid = uuid(de: id) { telas[uuid] = id }
        }
        if let espacos = espacosGerenciados(),
           let cheias = cheias(espacos: espacos, telas: telas) {
            return cheias
        }
        return porJanelas()
    }

    /// A decisão pura: da resposta do gerenciador de Spaces para o conjunto de
    /// displays. `nil` quando a resposta não tem o formato esperado — quem
    /// chama cai na reserva em vez de concluir "ninguém em tela cheia".
    static func cheias(espacos: [[String: Any]],
                       telas: [String: CGDirectDisplayID]) -> Set<CGDirectDisplayID>? {
        guard !espacos.isEmpty else { return nil }
        var ids = Set<CGDirectDisplayID>()
        for entrada in espacos {
            guard let display = entrada["Display Identifier"] as? String,
                  let atual = entrada["Current Space"] as? [String: Any],
                  let tipo = atual["type"] as? Int else { return nil }
            guard tipo == tipoTelaCheia else { continue }
            if display == displayUnico {
                // Space único: a tela cheia de uma apaga as outras, então o
                // notch não tem o que mostrar em nenhuma
                ids.formUnion(telas.values)
            } else if let id = telas[display] {
                ids.insert(id)
            }
        }
        return ids
    }

    // MARK: - O gerenciador de Spaces

    private typealias ConexaoFn = @convention(c) () -> Int32
    private typealias EspacosFn = @convention(c) (Int32) -> Unmanaged<CFArray>?

    // Símbolos sem header público, resolvidos em tempo de execução: se um
    // macOS futuro tirar algum, o app continua abrindo e usa a reserva.
    private static let funcoes: (conexao: ConexaoFn, espacos: EspacosFn)? = {
        let handle = dlopen(nil, RTLD_LAZY)
        guard let conexao = dlsym(handle, "CGSMainConnectionID"),
              let espacos = dlsym(handle, "CGSCopyManagedDisplaySpaces") else { return nil }
        return (unsafeBitCast(conexao, to: ConexaoFn.self),
                unsafeBitCast(espacos, to: EspacosFn.self))
    }()

    private static func espacosGerenciados() -> [[String: Any]]? {
        guard let funcoes else { return nil }
        return funcoes.espacos(funcoes.conexao())?.takeRetainedValue() as? [[String: Any]]
    }

    private static func uuid(de id: CGDirectDisplayID) -> String? {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String?
    }

    private static func displayID(of screen: NSScreen) -> CGDirectDisplayID {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        return screen.deviceDescription[key] as? CGDirectDisplayID ?? 0
    }

    // MARK: - Reserva: a lista de janelas

    /// Janela de outro processo, na camada normal, visível e cobrindo o frame
    /// inteiro da tela = tela cheia. `kCGWindowBounds` tem origem no
    /// topo-esquerdo da tela principal, o oposto do `NSScreen.frame` — daí a
    /// conversão de Y.
    // ponytail: só roda se o gerenciador de Spaces não responder. Não vê Split
    // View (nenhuma das duas janelas cobre a tela sozinha), erra na tela com
    // notch quando o Space de tela cheia lista a própria barra de menus, e só
    // enxerga o estado final depois da animação de troca de Space.
    private static func porJanelas() -> Set<CGDirectDisplayID> {
        let opts: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let janelas = CGWindowListCopyWindowInfo(opts, kCGNullWindowID) as? [[String: Any]],
              let primeira = NSScreen.screens.first else { return [] }
        let meuPID = ProcessInfo.processInfo.processIdentifier

        let cheias: [CGRect] = janelas.compactMap { j in
            guard (j[kCGWindowLayer as String] as? Int) == 0,
                  (j[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  (j[kCGWindowOwnerPID as String] as? Int32) != meuPID,
                  let b = j[kCGWindowBounds as String] as? [String: CGFloat],
                  let x = b["X"], let y = b["Y"], let w = b["Width"], let h = b["Height"]
            else { return nil }
            return CGRect(x: x, y: y, width: w, height: h)
        }
        guard !cheias.isEmpty else { return [] }

        // janela maximizada numa tela com notch tem o mesmo retângulo de uma em
        // tela cheia (a barra de menus mede o mesmo que o notch). O que separa as
        // duas é a barra de menus: em tela cheia ela some da tela.
        let barras: [CGRect] = ((CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID)
            as? [[String: Any]]) ?? []).compactMap { j in
            guard (j[kCGWindowName as String] as? String) == "Menubar",
                  let b = j[kCGWindowBounds as String] as? [String: CGFloat],
                  let x = b["X"], let y = b["Y"], let w = b["Width"], let h = b["Height"]
            else { return nil }
            return CGRect(x: x, y: y, width: w, height: h)
        }

        var ids = Set<CGDirectDisplayID>()
        for screen in NSScreen.screens {
            // em tela com notch o app em tela cheia não desce até a faixa do
            // notch: a janela começa abaixo do safe area, não no topo da tela
            let f = screen.frame
            let topo = screen.safeAreaInsets.top
            let cg = CGRect(x: f.minX, y: primeira.frame.maxY - f.maxY + topo,
                            width: f.width, height: f.height - topo)
            let cgTela = CGRect(x: f.minX, y: primeira.frame.maxY - f.maxY,
                                width: f.width, height: f.height)
            if barras.contains(where: { $0.intersects(cgTela) }) { continue }
            if cheias.contains(where: { $0.insetBy(dx: -1, dy: -1).contains(cg) }) {
                ids.insert(displayID(of: screen))
            }
        }
        return ids
    }
}
