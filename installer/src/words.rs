//! The few words shown outside the page: the tray menu and the notifications. The page's own are in `ui/text/`.

pub struct Words {
    pub open: &'static str,
    pub quit: &'static str,
    pub renew_failed: &'static str,
    pub ends_soon: &'static str,
}

pub fn of(language: &str) -> Words {
    match language {
        "ru" => Words {
            open: "Открыть",
            quit: "Выйти",
            renew_failed: "Не получилось продлить подпись AstraGram. Открой установщик, там написано, что сделать.",
            ends_soon: "Подпись AstraGram скоро закончится. Подключи iPhone к компьютеру и открой установщик.",
        },
        "uk" => Words {
            open: "Відкрити",
            quit: "Вийти",
            renew_failed: "Не вдалося продовжити підпис AstraGram. Відкрий інсталятор, там написано, що робити.",
            ends_soon: "Підпис AstraGram скоро закінчиться. Підключи iPhone до комп’ютера й відкрий інсталятор.",
        },
        "es" => Words {
            open: "Abrir",
            quit: "Salir",
            renew_failed: "No se ha podido renovar la firma de AstraGram. Abre el instalador para ver qué hacer.",
            ends_soon: "La firma de AstraGram está a punto de caducar. Conecta el iPhone y abre el instalador.",
        },
        "pt" => Words {
            open: "Abrir",
            quit: "Encerrar",
            renew_failed: "Não foi possível renovar a assinatura do AstraGram. Abra o instalador para ver o que fazer.",
            ends_soon: "A assinatura do AstraGram está prestes a expirar. Conecte o iPhone e abra o instalador.",
        },
        "de" => Words {
            open: "Öffnen",
            quit: "Beenden",
            renew_failed: "Die Signatur von AstraGram konnte nicht verlängert werden. Öffne das Installationsprogramm, dort steht, was zu tun ist.",
            ends_soon: "Die Signatur von AstraGram läuft bald ab. Verbinde dein iPhone und öffne das Installationsprogramm.",
        },
        "fr" => Words {
            open: "Ouvrir",
            quit: "Quitter",
            renew_failed: "La signature d’AstraGram n’a pas pu être renouvelée. Ouvre l’installateur pour voir quoi faire.",
            ends_soon: "La signature d’AstraGram expire bientôt. Branche ton iPhone et ouvre l’installateur.",
        },
        "tr" => Words {
            open: "Aç",
            quit: "Çık",
            renew_failed: "AstraGram imzası yenilenemedi. Ne yapman gerektiğini görmek için yükleyiciyi aç.",
            ends_soon: "AstraGram imzasının süresi dolmak üzere. iPhone’unu bağla ve yükleyiciyi aç.",
        },
        _ => Words {
            open: "Open",
            quit: "Quit",
            renew_failed: "The AstraGram signature could not be renewed. Open the installer to see what to do.",
            ends_soon: "The AstraGram signature is about to expire. Connect your iPhone and open the installer.",
        },
    }
}
