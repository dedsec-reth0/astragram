# AstraGram для iOS: сборка и публикация

AstraGram здесь — это Telegram для iOS (исходники Telegram-iOS) с добавленными функциями. Как поставить
готовую сборку, написано в [README](../README.md#установка); этот файл о том, как сборка получается.

## Как устроена сборка

Сейчас релизы собираются на MacBook: так быстрее. Команда сборки запускается через
[with-signing-keychain.sh](scripts/with-signing-keychain.sh). Ниже описан запасной путь через GitHub Actions.

Windows не умеет собирать iOS-приложения, поэтому сборка идёт на macOS-раннере GitHub Actions (образ `xcode-27`,
Xcode 27.1). Полная сборка Telegram занимает несколько часов, повторная с кэшем — около часа. Если одно задание не
укладывается в лимит GitHub (6 часов), workflow сохраняет кэш и сам запускает следующее задание, которое продолжает
с того же места.

IPA собирается без подписи Apple, с тестовой подписью из `build-system/fake-codesigning`. AltStore переподписывает
его вашим Apple ID при установке.

## Запуск

Каждый push в ветку `master` запускает workflow [Build AstraGram](../.github/workflows/build.yml). Коммит с `[skip ci]`
в сообщении сборку не запускает.

```powershell
gh run list --repo dedsec-reth0/astragram --limit 3
gh run watch --repo dedsec-reth0/astragram
```

## Что публикуется

В IPA нет ключей Telegram API: каждый вводит свои при первом запуске. Поэтому сборка публикуется открыто.

После удачной сборки [publish_release.py](ci/publish_release.py):

1. создаёт релиз `v<версия>-<сборка>` с двумя файлами:
   - `AstraGram-<версия>-<сборка>.ipa` — без расширений приложения, нужен 1 App ID (бесплатный Apple ID);
   - `AstraGram-<версия>-<сборка>-full.ipa` — со всеми расширениями, нужно 7 App ID;
   Обычный IPA носит ID официального Telegram, поэтому iOS не ставит его рядом с Telegram; менять ID нельзя, иначе
   у нынешних пользователей обновление встанет пустым приложением. Для новых [separate_ipa.py](ci/separate_ipa.py)
   делает ту же сборку с ID `com.astragram.ios`: файлы `…-separate.ipa` и `…-separate-full.ipa` в пре-релизе `separate`;
2. обновляет источник AltStore (в нём две записи: «AstraGram» и «AstraGram рядом с Telegram»), адрес которого не меняется:

   ```
   https://github.com/dedsec-reth0/astragram/releases/download/sidestore-source/source.json
   ```
3. обновляет источник PlayCover (Mac, Apple Silicon), адрес которого тоже не меняется:

   ```
   https://github.com/dedsec-reth0/astragram/releases/download/sidestore-source/playcover.json
   ```

   Рядом лежит `playcover-itunes.json` — иконка и описание для PlayCover (в форме ответа iTunes-поиска). PlayCover
   показывает только последнюю сборку и предлагает обновление, когда её `version` новее установленной (сверяется
   `CFBundleShortVersionString`, `13.2.<сборка>`). Файл несёт SHA-256 (`digest` ассета релиза), который PlayCover
   сверяет со скачанным IPA.

Описание сборки для релиза, AltStore и PlayCover берётся из [WHATSNEW.md](WHATSNEW.md): его правят вместе с изменениями.

Обновить оформление источника без новой сборки:

```powershell
$env:GITHUB_REPOSITORY = "dedsec-reth0/astragram"
python astragram/ci/publish_release.py --refresh-source
```

## Ограничения установки через AltStore

- Бесплатный Apple ID подписывает на 7 дней: раз в неделю нажимайте **Refresh All**.
- У бесплатного Apple ID 10 App ID на 7 дней, поэтому по умолчанию ставится IPA без расширений (нет виджета,
  «Поделиться» и расширений уведомлений).
- Серверы Telegram отправляют push только приложениям, чей APNs-сертификат им известен; у переподписанной сборки
  такого нет, поэтому уведомления при закрытом приложении не приходят.

## Где настройки AstraGram

**Настройки → AstraGram.** Историю правок сообщения открывает долгое нажатие на отредактированное сообщение →
**История правок**.
