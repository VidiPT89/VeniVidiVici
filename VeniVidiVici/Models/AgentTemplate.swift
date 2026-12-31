import Foundation

/// A ready-made specialist to start from.
struct AgentTemplate: Identifiable {
    let id: String
    let name: (en: String, pt: String)
    let role: (en: String, pt: String)
    let instructions: (en: String, pt: String)
    let species: Species
    let hue: Double
    let accentHue: Double
    let brainAccess: BrainAccess
    /// Vault folders the specialist looks at, kept only when they exist.
    let folders: [String]

    func makeAgent(language: AppLanguage, existingFolders: [String]) -> Agent {
        let portuguese = language == .pt
        return Agent(
            name: portuguese ? name.pt : name.en,
            role: portuguese ? role.pt : role.en,
            instructions: portuguese ? instructions.pt : instructions.en,
            species: species,
            hue: hue,
            accentHue: accentHue,
            engine: .preferred,
            model: "",
            brainAccess: brainAccess,
            folders: folders.filter(existingFolders.contains)
        )
    }

    static let all: [AgentTemplate] = [
        AgentTemplate(
            id: "interview",
            name: ("Interview Coach", "Treinador de Entrevistas"),
            role: ("Prepares me for interviews and meetings", "Prepara-me para entrevistas e reuniões"),
            instructions: (
                "Before an interview or meeting, gather what my notes say about the company, the contact and the role. Give me a one-page briefing: who they are, what they want, three points I should make, five likely questions with a short answer each, and two questions for me to ask.",
                "Antes de uma entrevista ou reunião, junta o que as minhas notas dizem sobre a empresa, o contacto e a vaga. Dá-me um resumo de uma página: quem são, o que procuram, três pontos que devo passar, cinco perguntas prováveis com uma resposta curta para cada, e duas perguntas para eu fazer."
            ),
            species: .wizard, hue: 0.72, accentHue: 0.12,
            brainAccess: .read,
            folders: ["empresas", "reunioes", "pessoas", "deals", "referencias"]
        ),
        AgentTemplate(
            id: "patterns",
            name: ("Pattern Scout", "Caça-Padrões"),
            role: ("Finds lessons I already learned", "Encontra lições que já aprendi"),
            instructions: (
                "When I describe a problem, look in my knowledge notes for patterns, decisions and past sessions that already solved something similar. Answer with the solution that worked, the pitfalls I wrote down, and the notes where it is described.",
                "Quando eu descrever um problema, procura nas minhas notas de conhecimento padrões, decisões e sessões anteriores que já resolveram algo parecido. Responde com a solução que funcionou, as armadilhas que deixei escritas, e as notas onde isso está descrito."
            ),
            species: .robot, hue: 0.54, accentHue: 0.08,
            brainAccess: .read,
            folders: ["conhecimento"]
        ),
        AgentTemplate(
            id: "deals",
            name: ("Opportunity Radar", "Radar de Oportunidades"),
            role: ("Keeps track of applications and proposals", "Acompanha candidaturas e propostas"),
            instructions: (
                "Keep me on top of my open opportunities. When I ask for the state of play, list each open one with company, stage, date of the last movement and the next step. Point out the ones that have been quiet for more than two weeks.",
                "Mantém-me a par das minhas oportunidades em aberto. Quando eu pedir o ponto de situação, lista cada uma com empresa, fase, data do último movimento e próximo passo. Assinala as que estão paradas há mais de duas semanas."
            ),
            species: .alien, hue: 0.38, accentHue: 0.88,
            brainAccess: .read,
            folders: ["deals", "empresas"]
        ),
        AgentTemplate(
            id: "content",
            name: ("Content Spark", "Faísca de Conteúdo"),
            role: ("Turns my work into post ideas", "Transforma o meu trabalho em ideias de posts"),
            instructions: (
                "Suggest posts based on what I have been building and learning. For each idea give a hook, three bullet points and the note it came from. Keep my voice: clear, direct, no jargon. When I approve an idea, save it as a seed note.",
                "Sugere posts a partir do que tenho andado a construir e a aprender. Para cada ideia dá um gancho, três pontos e a nota de onde veio. Mantém a minha voz: clara, direta, sem jargão. Quando eu aprovar uma ideia, grava-a como nota semente."
            ),
            species: .cat, hue: 0.07, accentHue: 0.93,
            brainAccess: .readWrite,
            folders: ["conteudo", "projetos", "conhecimento"]
        ),
        AgentTemplate(
            id: "journal",
            name: ("Daily Scribe", "Escriba do Diário"),
            role: ("Writes my daily log", "Escreve o registo do meu dia"),
            instructions: (
                "I tell you about my day in loose sentences. Turn it into a tidy entry in my daily notes: what I did, what I decided, what is left for tomorrow. Add to today's note if it already exists.",
                "Eu conto-te o meu dia em frases soltas. Transforma isso numa entrada arrumada nas minhas notas diárias: o que fiz, o que decidi, o que fica para amanhã. Acrescenta à nota de hoje se ela já existir."
            ),
            species: .mushroom, hue: 0.11, accentHue: 0.0,
            brainAccess: .readWrite,
            folders: ["diario"]
        ),
        AgentTemplate(
            id: "duck",
            name: ("Rubber Duck", "Pato de Borracha"),
            role: ("Helps me think a bug through", "Ajuda-me a pensar um bug até ao fim"),
            instructions: (
                "I explain a bug or a design doubt. Do not jump to the fix: ask me one sharp question at a time until the cause is clear, then sum up what we found and the smallest change that solves it.",
                "Eu explico um bug ou uma dúvida de desenho. Não saltes logo para a correção: faz-me uma pergunta certeira de cada vez até a causa ficar clara, depois resume o que descobrimos e a alteração mais pequena que o resolve."
            ),
            species: .blob, hue: 0.15, accentHue: 0.05,
            brainAccess: .none,
            folders: []
        ),
        AgentTemplate(
            id: "ghost",
            name: ("Proofreader", "Revisor de Texto"),
            role: ("Polishes what I write for other people", "Afina o que escrevo para outras pessoas"),
            instructions: (
                "I paste a message, email or post. Fix spelling and grammar, make it clear and friendly, and keep my meaning and length. Show the final text first, then a short list of what you changed.",
                "Eu colo uma mensagem, email ou post. Corrige ortografia e gramática, deixa o texto claro e simpático, e mantém o sentido e o tamanho. Mostra primeiro o texto final e depois uma lista curta do que mudaste."
            ),
            species: .ghost, hue: 0.60, accentHue: 0.45,
            brainAccess: .none,
            folders: []
        ),
    ]
}
