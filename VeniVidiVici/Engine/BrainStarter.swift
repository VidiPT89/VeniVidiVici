import Foundation

/// Builds a first Second Brain for someone who has none: a few folders and two notes explaining them.
enum BrainStarter {
    /// The folders the ready-made specialists look for.
    static let folders = ["inbox", "diario", "conhecimento", "projetos"]

    /// Creates the folder and what goes in it. Nothing that is already there is replaced.
    static func create(at folder: URL, portuguese: Bool) throws {
        let files = FileManager.default
        for name in folders {
            try files.createDirectory(at: folder.appendingPathComponent(name), withIntermediateDirectories: true)
        }
        let notes = [
            (portuguese ? "Bem-vindo.md" : "Welcome.md", welcome(portuguese: portuguese)),
            ("AGENTS.md", rules(portuguese: portuguese)),
        ]
        for (name, text) in notes {
            let url = folder.appendingPathComponent(name)
            if !files.fileExists(atPath: url.path) {
                try Data(text.utf8).write(to: url, options: .withoutOverwriting)
            }
        }
    }

    static func welcome(portuguese: Bool) -> String {
        portuguese ? """
        # Bem-vindo ao teu Segundo Cérebro

        Isto é só uma pasta com notas em Markdown. Podes abri-la com qualquer editor de texto, ou com o Obsidian.

        ## As pastas

        - `inbox/`: onde cai o que ainda não foi arrumado. «Guardar no cérebro» grava aqui.
        - `diario/`: uma nota por dia.
        - `conhecimento/`: o que aprendeste e queres voltar a encontrar.
        - `projetos/`: uma pasta ou nota por projeto.

        Podes mudar nomes, apagar pastas e criar outras. Os agents só veem o que estiver dentro desta pasta, e só os que tiverem acesso de escrita a podem alterar.

        As regras que os agents seguem aqui estão em `AGENTS.md`. Muda-as à tua maneira.

        """ : """
        # Welcome to your Second Brain

        This is just a folder of Markdown notes. You can open it with any text editor, or with Obsidian.

        ## The folders

        - `inbox/`: where things land before they are filed. "Save to brain" writes here.
        - `diario/`: one note per day.
        - `conhecimento/`: what you learned and want to find again.
        - `projetos/`: one folder or note per project.

        Rename them, delete them, add your own. Agents only see what is inside this folder, and only those with write access can change it.

        The rules agents follow here are in `AGENTS.md`. Change them to suit you.

        """
    }

    static func rules(portuguese: Bool) -> String {
        portuguese ? """
        # Regras deste Segundo Cérebro

        - Escreve em português de Portugal.
        - Notas novas sem sítio certo vão para `inbox/`.
        - O diário fica em `diario/`, uma nota por dia, com o nome `AAAA-MM-DD.md`.
        - Nunca apagues notas. Para acrescentar a uma nota que já existe, escreve no fim.
        - Dá nomes curtos e claros aos ficheiros, em minúsculas e com hífenes.

        """ : """
        # Rules of this Second Brain

        - New notes with no obvious place go to `inbox/`.
        - The journal lives in `diario/`, one note per day, named `YYYY-MM-DD.md`.
        - Never delete notes. To add to a note that already exists, write at the end.
        - Give files short, clear names, in lowercase with hyphens.

        """
    }
}
