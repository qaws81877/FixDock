// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

import Foundation

/// One release's changes, as its GitHub release notes list them. Items keep
/// inline Markdown (bold, code) for `ReleaseNotesText.inline`.
struct ChangelogEntry {
    let version: String
    /// yyyy-MM-dd, the day the release was published (UTC).
    let date: String
    let english: [String]
    let korean: [String]
}

/// What one launch shows of `Changelog` after an update, and the version it
/// stores in `DefaultsKey.whatsNewShownVersion`.
struct WhatsNew {
    /// Newest first. Empty shows nothing.
    let entries: [ChangelogEntry]
    /// nil leaves the stored version as it is.
    let record: String?

    static let nothing = WhatsNew(entries: [], record: nil)
}

/// Settings › Update log, and what's new after an update. Newest first. Every release adds its entry here in
/// both languages before it is tagged; `Tools/check-shell.py` fails when the
/// first entry is not the version in `Resources/Info.plist`.
enum Changelog {
    static let entries: [ChangelogEntry] = [
        ChangelogEntry(
            version: "1.5.0", date: "2026-12-30",
            english: [
                "**Quit and close protection for Esc:** in the browsers and apps you pick, one press of Esc by mistake no longer closes the web pop-up you are writing in. Press it twice quickly to send it, or choose hold or an extra modifier. Turn it on in Settings › Quit and close protection. It cannot stop a pop-up that closes on a click outside it.",
            ],
            korean: [
                "**Esc도 종료·닫기 보호:** 고른 브라우저와 앱에서는 실수로 Esc를 한 번 눌러도 내용을 쓰던 웹 팝업이 닫히지 않습니다. 빠르게 두 번 누르면 전달되고, 길게 누르기나 보조 키로 바꿀 수도 있습니다. 설정 › 종료·닫기 보호에서 켭니다. 창 바깥을 클릭해 닫히는 팝업은 막지 못합니다.",
            ]
        ),
        ChangelogEntry(
            version: "1.4.3", date: "2026-12-19",
            english: [
                "**Korean/English auto-fix:** a word in \"Always fix to these words\" now changes even when typed with Shift held on 2-Set, keeping the capitals you typed, such as WUR or Wur. A word that is not in the list stays as typed.",
            ],
            korean: [
                "**한/영 자동 교정:** '항상 이렇게 고칠 낱말'에 있는 낱말은 2벌식에서 Shift를 누른 채 쳐도 영어로 바뀌고, 대문자는 친 그대로 둡니다(예: WUR, Wur). 목록에 없는 낱말은 지금처럼 그대로 둡니다.",
            ]
        ),
        ChangelogEntry(
            version: "1.4.2", date: "2026-12-17",
            english: [
                "**Korean/English auto-fix:** after a key such as Fn or Caps Lock that switched nothing, auto-fix no longer goes quiet and leaves words typed in the wrong layout until you switch the input source twice.",
                "**Fast Korean/English switch:** if a system settings write fails partway, Caps Lock keeps working and turning the switch off puts your settings back.",
            ],
            korean: [
                "**한/영 자동 교정:** Fn이나 Caps Lock처럼 입력 소스를 바꾸지 않은 키를 누른 뒤 교정이 멈춰, 입력 소스를 두 번 바꿀 때까지 잘못된 자판으로 친 낱말을 그대로 두던 문제를 고쳤습니다.",
                "**빠른 한/영 전환:** 시스템 설정 쓰기가 중간에 실패해도 Caps Lock이 계속 동작하고, 전환을 끄면 설정이 제대로 돌아옵니다.",
            ]
        ),
        ChangelogEntry(
            version: "1.4.1", date: "2026-12-16",
            english: [
                "**Korean/English auto-fix:** a word typed in the wrong layout is no longer sometimes erased with nothing typed back. This happened in fields that show the erase late, such as a chat app's message box; FixDock now reads such a field again before it gives up.",
            ],
            korean: [
                "**한/영 자동 교정:** 잘못된 자판으로 친 낱말을 지운 뒤 아무것도 다시 입력하지 않던 문제를 고쳤습니다. 채팅 앱 입력란처럼 지운 결과를 늦게 보여 주는 입력칸에서 생겼고, 이제 그런 입력칸은 포기하기 전에 다시 읽습니다.",
            ]
        ),
        ChangelogEntry(
            version: "1.4.0", date: "2026-12-16",
            english: [
                "**A new clipboard history window.** A chip row switches between all of the history and pinned items, each row shows the app it was copied from and how long ago, and the detail ends in a line with the app, the time and the size. ⌘K opens the actions with a search field: type part of a command's name to find it.",
                "**Edit what you copied:** ⌘E opens a text item in its own editor, a picture in the screenshot editor and a colour in the new colour editor. The item keeps what was first copied, so you can go back to the original.",
                "**Several items at once:** pick several with Shift-↑/↓ or ⌘-click and paste their text as one, drag an item into another app, and bring back a deleted item with ⌘Z while the window is open.",
                "**Pins, filters and a temporary history:** name your pins (⌘R) and put them in order, and filter the list by character count. A temporary history for screen sharing keeps your own history out of sight until you end it. Lowering a limit in Settings first says how many items it deletes.",
                "**New clipboard history options, off until you turn them on:** read text in images so the search finds pictures by their words, keep the formatting of copied text, add new screenshots, show recent files from folders, show link previews, and quick cycle paste (press the history shortcut's key again to step through items). Each first says what it reads, keeps and sends.",
                "**Edit selected text with a shortcut:** with text selected in any app, a shortcut you record opens it in the text editor, and Paste puts your edit in its place. Turn it on in Settings › Clipboard history.",
                "**Screenshots:** in the capture overlay, T copies the text in an area and ⇧C opens the colour under the pointer in the colour editor. The editor gains a speech balloon, dashed lines, outlined text, crop ratios, rotate and flip, ⌘D to duplicate a mark, and export to PNG, JPEG, HEIC or TIFF.",
                "**Text snippets:** a snippet library with folders and search (turn it on in Settings › Text snippets), Korean date variables such as `{{date-ko}}`, `{{cursor}}` to place the cursor, and Export Snippets… and Import Snippets… to move your snippets alone to another Mac.",
                "**Steadier typing tools:** snippets and auto-fix come back by themselves when they stop working, without switching the input source twice. A key tap that macOS keeps switching off rests for a while instead of stalling input, and auto-fix while typing works in chat apps' message boxes.",
            ],
            korean: [
                "**새 클립보드 기록 창.** 칩 줄로 전체 기록과 고정 항목을 오가고, 줄마다 복사한 앱과 지난 시간이 나오며, 자세히 보기 끝에 앱, 시간, 크기가 나옵니다. ⌘K로 여는 동작 메뉴에 검색칸이 생겨 명령 이름 일부를 쳐서 찾을 수 있습니다.",
                "**복사한 것 편집:** ⌘E로 텍스트 항목은 전용 편집기에서, 그림은 스크린샷 편집기에서, 색은 새 색상 편집기에서 엽니다. 처음 복사한 내용이 남아 있어 원본으로 돌아갈 수 있습니다.",
                "**여러 항목 한 번에:** Shift-↑/↓나 ⌘-클릭으로 여러 개를 골라 텍스트를 하나로 붙여넣고, 항목을 다른 앱으로 끌어다 놓을 수 있습니다. 창이 열려 있는 동안에는 지운 항목을 ⌘Z로 되돌립니다.",
                "**고정 항목, 필터, 임시 히스토리:** 고정 항목에 이름을 붙이고(⌘R) 순서를 바꾸며, 글자 수로 목록을 거를 수 있습니다. 화면 공유용 임시 히스토리를 켜면 끝낼 때까지 내 기록이 보이지 않습니다. 설정에서 한도를 낮추면 지울 항목 수를 먼저 알려 줍니다.",
                "**켜야 동작하는 클립보드 기록 옵션:** 이미지 속 글자 읽기(그림 속 낱말로 검색), 복사한 글의 서식 보관, 새 스크린샷 가져오기, 폴더의 최근 파일 보기, 링크 미리보기 보기, 빠른 순환 붙여넣기(기록 단축키의 글쇠를 다시 눌러 항목을 넘김). 켜기 전에 무엇을 읽고 남기고 보내는지 먼저 알려 줍니다.",
                "**단축키로 선택한 글 편집:** 어느 앱에서든 글을 고르고 직접 정한 단축키를 누르면 텍스트 편집기에서 열리고, 붙여넣기를 누르면 고친 글이 그 자리에 들어갑니다. 설정 › 클립보드 기록에서 켭니다.",
                "**스크린샷:** 캡처 화면에서 T는 영역 안의 글자를 복사하고, ⇧C는 포인터 아래 색을 색상 편집기에서 엽니다. 편집기에 말풍선, 점선, 외곽선 글자, 자르기 비율, 회전·뒤집기, 표시 복제(⌘D), PNG·JPEG·HEIC·TIFF 내보내기가 생겼습니다.",
                "**상용구:** 폴더와 검색이 있는 상용구 보관함(설정 › 상용구에서 켬), `{{date-ko}}` 같은 한국어 날짜 변수, 커서 자리를 정하는 `{{cursor}}`, 상용구만 다른 Mac으로 옮기는 스니펫 내보내기…와 스니펫 가져오기…가 생겼습니다.",
                "**더 안정적인 입력 도구:** 상용구와 자동 교정이 멈추면 입력 소스를 두 번 바꾸지 않아도 스스로 돌아옵니다. macOS가 계속 꺼 버리는 키 탭은 입력을 붙잡지 않도록 잠시 쉬고, 치는 도중 자동 교정이 채팅 앱 입력란에서도 동작합니다.",
            ]
        ),
        ChangelogEntry(
            version: "1.3.0", date: "2026-12-12",
            english: [
                "**Barcode scanner receiver, a new tool.** A compatible iPhone scanner app you connect sends what it scans, and FixDock types it into the field you are typing in, with Tab between values and Return after the last. Turn it on in its Settings page: a device pairs with a QR code and a four-digit code, values travel only on your local network with a key kept in your Keychain, and they are typed only into the apps you choose. An app not on your list asks first, and the page keeps a log of the newest 500 values on this Mac.",
                "**What's new:** after an update, this window opens once with the changes since the version it last showed. Settings › Update log keeps every release.",
                "**Korean/English auto-fix (beta) in Spotlight:** it now works in Spotlight's panel, the first word after ⌘Space included, and an app you exclude is judged by where the keys go.",
                "**Fixes land where they should:** before typing a fix, auto-fix checks that the erase took, that nothing is still being composed, that the app did not change and that secure input is off. A plausible word you meant is left as typed, and ⌘Z right after a fix brings your word back.",
                "**On This Mac:** the auto-fix page shows how many words it changed in the last 14 days and how many of those you undid with ⌘Z. Only the counts are kept, on this Mac.",
                "**Cleaner:** Unfinished downloads keeps a download that an app still has open and removes only `.download`, `.crdownload` and `.part`, so a file of your own ending in `.partial` stays.",
                "**A preset for a colleague:** Export Preset… in Settings › Advanced saves a file with the setup only.",
                "**Recording and capture:** a window recording that has to record all Mac sound says so, the missing-microphone message shows before the countdown, and a scrolling capture that stops at its limit says so. Esc cancels a scrolling capture.",
            ],
            korean: [
                "**바코드 스캐너 수신, 새 도구.** 연결한 아이폰 바코드 스캐너 앱이 보낸 값을 지금 입력 중인 칸에 쳐 줍니다. 값 사이에는 Tab, 마지막에는 Return을 칩니다. 설정 페이지에서 켜며, 기기는 QR 코드와 네 자리 확인 코드로 연결합니다. 값은 키체인에 둔 키로 로컬 네트워크에서만 주고받고, 고른 앱에만 입력합니다. 목록에 없는 앱이면 먼저 묻고, 받은 기록은 최근 500개를 이 Mac에 남깁니다.",
                "**새 기능 안내:** 업데이트한 뒤 이 창이 한 번 열려, 지난번에 보여 준 버전 이후의 변화를 보여 줍니다. 모든 버전의 변화는 설정 › 업데이트 로그에서 볼 수 있습니다.",
                "**Spotlight에서도 한/영 자동 교정(베타):** Spotlight 창에서도 동작하며 ⌘Space 뒤 첫 낱말도 고칩니다. 제외한 앱은 글쇠가 실제로 들어가는 곳을 기준으로 판단합니다.",
                "**엉뚱한 곳에 들어가지 않는 교정:** 고친 글을 치기 전에 지우기가 끝났는지, 조합 중인 글자가 없는지, 앱이 바뀌지 않았는지, 보안 입력이 꺼져 있는지 확인합니다. 그럴듯한 낱말은 친 그대로 두고, 고친 직후 ⌘Z를 누르면 친 낱말로 돌아갑니다.",
                "**이 Mac에서:** 자동 교정 페이지에 최근 14일 동안 바꾼 낱말 수와 그중 ⌘Z로 되돌린 수가 나옵니다. 횟수만 이 Mac에 남깁니다.",
                "**Mac 정리:** 미완료 다운로드는 앱이 아직 열고 있는 다운로드를 남기고 `.download`, `.crdownload`, `.part`만 지웁니다. `.partial`로 끝나는 내 파일은 이제 지우지 않습니다.",
                "**동료에게 줄 프리셋:** 설정 › 고급의 프리셋 내보내기…는 구성만 담은 파일을 만듭니다.",
                "**녹화와 캡처:** 창 녹화가 Mac 전체 소리를 기록해야 할 때 알려 주고, 마이크가 없다는 안내는 카운트다운 전에 보여 줍니다. 스크롤 캡처가 한계에 걸려 멈추면 알려 주며, Esc로 스크롤 캡처를 취소할 수 있습니다.",
            ]
        ),
        ChangelogEntry(
            version: "1.2.0", date: "2026-11-23",
            english: [
                "**Korean/English auto-fix, a new tool (beta).** A word typed on the wrong layout is fixed when you press Space, Tab or Return: `dkssud` becomes 안녕, `ㅗ디ㅣㅐ` becomes hello. It judges on this Mac with word lists bundled in the app and sends nothing, rests in password fields and in apps you exclude, and ⌘Z puts a fixed word back. It is an experimental feature, still being tuned.",
                "**Fix while typing:** switch it on and a word changes as you type it, before the Space. `deploygkfrpdy` on the English layout shows deploy할게요 on its way, and ⌘Z brings back the English letters.",
                "**Your own word lists:** add words to always fix or to never change, and a fix you undo with ⌘Z three times is learned as a word to leave alone. Only these words are saved, on this Mac. ⌃⌥⌘K turns auto-fix on or off, and a short notice on screen shows which.",
                "**English with a Korean ending:** `stagingdp` becomes staging에, and `pushrk` becomes push가. The English part stays English and the ending turns Korean, also for names and short codes like API에서 and mp3에.",
                "**Developer names:** about 300 names such as terraform, vercel and ghostty count as English words. A name no list holds (herdr, supabase) is fixed too when its keys read clearly as English.",
                "**Text snippets:** keys you type while a snippet expands or a multi-line paste is under way now arrive after it, in order, instead of landing in front of the paste.",
            ],
            korean: [
                "**한/영 자동 교정, 새 도구(베타).** 한/영을 잘못 두고 친 낱말을 Space, Tab, Return을 누를 때 고칩니다. `dkssud`는 안녕, `ㅗ디ㅣㅐ`는 hello가 됩니다. 앱에 들어 있는 낱말 목록으로 이 Mac 안에서만 판단하고 아무것도 보내지 않으며, 비밀번호 입력란과 제외한 앱에서는 쉬고, ⌘Z로 고친 낱말을 되돌릴 수 있습니다. 아직 다듬는 중인 실험 기능입니다.",
                "**치는 도중에도 교정:** 켜면 Space를 누르기 전에, 치는 중에 낱말이 바뀝니다. 영문 자판으로 친 `deploygkfrpdy`는 도중에 deploy할게요로 바뀌고, ⌘Z를 누르면 영문 글자로 돌아갑니다.",
                "**나만의 낱말 목록:** 항상 고칠 낱말과 바꾸지 않을 낱말을 직접 추가할 수 있고, 고침을 ⌘Z로 세 번 되돌린 낱말은 바꾸지 않을 낱말로 익힙니다. 저장하는 것은 이 낱말들뿐이며 이 Mac에만 남습니다. ⌃⌥⌘K로 자동 교정을 켜고 끄며, 화면에 잠깐 알림이 뜹니다.",
                "**영어에 한글 어미가 붙은 낱말:** `stagingdp`는 staging에, `pushrk`는 push가로 바뀝니다. 영어는 영어로 두고 조사와 어미만 한글로 바꾸며, API에서, mp3에 같은 이름과 짧은 코드에도 적용됩니다.",
                "**개발자 이름:** terraform, vercel, ghostty 같은 약 300개의 이름을 영어 낱말로 봅니다. 어느 목록에도 없는 이름(herdr, supabase)도 글쇠 배열이 분명히 영어로 읽히면 고칩니다.",
                "**텍스트 스니펫:** 스니펫이 펼쳐지거나 여러 줄을 붙여넣는 동안 친 글쇠가 그 뒤에 순서대로 들어갑니다. 전에는 붙여넣은 글보다 앞에 들어갈 수 있었습니다.",
            ]
        ),
        ChangelogEntry(
            version: "1.1.1", date: "2026-11-12",
            english: [
                "**Tools for people who use a Mac in Korean.** FixDock now describes itself that way in the welcome screen and the README.",
                "**URL cleaner:** Naver's ad and NT tracking parameters (`NaPm`, `n_media`, `nt_source` and the rest) are removed from copied links on every site. Each can be switched off in Settings › URL cleaner.",
                "**Clipboard history:** the actions (⌘K or right-click) can paste text as the other keyboard layout would have typed it: `dkssud` becomes 안녕, `ㅗ디ㅣㅐ` becomes hello.",
                "**Media:** zipping files with Hangul or accented names no longer fails, and the names are stored so they read correctly on Windows.",
                "**Permissions:** installing several tools at once asks for one missing permission instead of opening System Settings once per tool; Features › Permissions lists the rest. Importing settings no longer opens a request just before the restart.",
            ],
            korean: [
                "**한국어로 Mac을 쓰는 사람을 위한 도구 모음.** 환영 화면과 README의 소개를 이렇게 바꿨습니다.",
                "**링크 정리:** 네이버 광고·NT 추적 매개변수(`NaPm`, `n_media`, `nt_source` 등)를 모든 사이트의 복사한 링크에서 지웁니다. 설정 › 링크 정리에서 이름별로 끌 수 있습니다.",
                "**클립보드 기록:** 동작 메뉴(⌘K 또는 오른쪽 클릭)에서 한/영을 잘못 두고 친 글을 바꿔 붙여넣습니다. `dkssud`는 안녕, `ㅗ디ㅣㅐ`는 hello가 됩니다.",
                "**미디어:** 한글이나 악센트가 든 이름의 파일을 zip으로 묶을 때 실패하던 문제를 고쳤고, Windows에서도 이름이 깨지지 않게 저장합니다.",
                "**권한:** 여러 도구를 한 번에 설치할 때 시스템 설정을 도구마다 열지 않고 빠진 권한 하나만 요청합니다. 나머지는 기능 › 권한에 표시됩니다. 설정 가져오기 직전에 권한 요청이 뜨지 않습니다.",
            ]
        ),
        ChangelogEntry(
            version: "1.1.0", date: "2026-11-11",
            english: [
                "**Safer self-update.** If the update helper stops partway through, FixDock now keeps the previous copy it moved aside instead of clearing it later, so a failed update can no longer leave you without a working FixDock.",
                "**Housekeeping.** Unused code and out-of-date comments were removed and a few descriptions were corrected. Nothing else about how FixDock works changes.",
            ],
            korean: [
                "**더 안전한 자동 업데이트.** 업데이트 도중 도우미가 멈춰도, 옆으로 옮겨 둔 이전 사본을 나중에 지우지 않고 보존합니다. 업데이트가 실패해도 쓸 수 있는 FixDock이 사라지지 않습니다.",
                "**내부 정리.** 쓰이지 않는 코드와 오래된 주석을 지우고 일부 설명을 바로잡았습니다. FixDock의 동작은 그대로입니다.",
            ]
        ),
        ChangelogEntry(
            version: "1.0.9", date: "2026-11-09",
            english: [
                "**The ⌘Q notice keeps working.** After FixDock had been running for a long time, the hold-to-quit notice could stop appearing at all. FixDock now resets it every time and shows it again if it did not reach the screen.",
                "**Korean snippet triggers.** Snippets with Korean triggers expand again while the Korean input source is on, alongside triggers made of Latin letters.",
            ],
            korean: [
                "**⌘Q 안내가 계속 잘 보입니다.** FixDock을 오래 켜 두면 길게 눌러 종료하라는 안내가 아예 안 보이게 될 수 있었습니다. 이제 띄울 때마다 상태를 새로 맞추고, 화면에 올라오지 않았으면 다시 띄웁니다.",
                "**한글 스니펫 트리거.** 한글로 등록한 스니펫 트리거가 한글 입력 상태에서 다시 펼쳐집니다. 영문 트리거도 함께 동작합니다.",
            ]
        ),
        ChangelogEntry(
            version: "1.0.8", date: "2026-11-09",
            english: [
                "**Smaller phone videos.** The resolution levels in video compression now shrink iPhone videos at every level instead of re-encoding them at a fixed rate. You can also type the target size instead of only stepping it.",
                "**Snippets in Korean input.** Snippet triggers made of Latin letters now expand while the Korean input source is on, so you no longer need to switch to English first.",
                "**Quit notice diagnostics.** FixDock records in its diagnostics log whether the ⌘Q notice actually appeared, to track down Macs where it does not show.",
                "**Settings fits the sidebar.** Settings opens tall enough to show the whole sidebar.",
            ],
            korean: [
                "**휴대폰 영상이 더 작아집니다.** 영상 압축의 해상도 단계(높음·중간·낮음)가 아이폰 영상을 정해진 비율로 다시 인코딩하지 않고 모든 단계에서 줄입니다. 목표 크기는 버튼뿐 아니라 숫자로도 입력할 수 있습니다.",
                "**한글 입력에서도 스니펫.** 영문으로 된 스니펫 트리거가 한글 입력 상태에서도 펼쳐집니다. 먼저 영문으로 바꾸지 않아도 됩니다.",
                "**종료 안내 진단.** ⌘Q 안내가 실제로 화면에 떴는지 진단 기록에 남겨, 안내가 보이지 않는 Mac의 원인을 찾습니다.",
                "**설정 창이 사이드바에 맞춰 열립니다.** 설정을 열면 사이드바 전체가 보이는 높이로 열립니다.",
            ]
        ),
        ChangelogEntry(
            version: "1.0.7", date: "2026-11-07",
            english: [
                "**Settings toolbar.** The sidebar button and Back/Forward now sit together right of the window buttons, with the current page's name beside them. Command-[ and Command-] go back and forward, Control-Command-S shows or hides the sidebar.",
                "**Search Settings.** Type in the field at the top of the sidebar to find a page or a setting on it, such as \"backup\" or \"microphone\". English words work in the Korean interface too. Choose a result to open its page.",
            ],
            korean: [
                "**설정 툴바.** 사이드바 버튼과 뒤로/앞으로 버튼이 창 버튼 오른쪽에 함께 있고, 그 옆에 현재 페이지 이름이 보입니다. Command-[와 Command-]로 뒤로/앞으로 가고, Control-Command-S로 사이드바를 보이거나 숨깁니다.",
                "**설정 검색.** 사이드바 맨 위 검색창에 입력하면 페이지와 그 안의 설정 항목(예: \"백업\", \"마이크\")을 찾습니다. 한국어 화면에서 영어로 검색해도 됩니다. 결과를 고르면 그 페이지가 열립니다.",
            ]
        ),
        ChangelogEntry(
            version: "1.0.6", date: "2026-11-06",
            english: [
                "**Install from a disk image.** Download `FixDock-1.0.6.dmg` from the release, open it and drag FixDock onto Applications. Double-clicking FixDock inside the image also works: it offers to move itself into Applications (a copy already there goes to the Trash) and reopens from there.",
                "**Permission guide.** When a tool needs Device Control and Data Access, Screen & System Audio Recording or Full Disk Access, FixDock opens that page in System Settings with a card beside it. Drag the FixDock icon from the card into the list and switch it on. Permission names now match the System Settings on your Mac.",
                "**Settings reorganized.** Permissions is now a tab in Settings › Features. Above the tool list, a bar shows how many tools are installed, with Install all and Remove all beside it. Shortcut, About, Update log and Advanced moved into a new App category at the bottom of the sidebar.",
                "**Update log.** Settings › Update log lists what changed in each version.",
                "**Advanced.** Settings › Advanced can export FixDock's settings to a file and import them back (the current settings are saved first, then FixDock restarts). Remove all permissions resets every permission given to FixDock and restarts it.",
            ],
            korean: [
                "**디스크 이미지로 설치.** 릴리스에서 `FixDock-1.0.6.dmg`를 받아 열고 FixDock을 Applications로 드래그합니다. 이미지 안의 FixDock을 더블클릭해도 됩니다. 응용 프로그램 폴더로 스스로 옮길지 묻고(이미 있던 복사본은 휴지통으로 갑니다) 그 위치에서 다시 엽니다.",
                "**권한 안내.** 도구에 기기 제어 및 데이터 접근, 화면 및 시스템 오디오 녹음, 전체 디스크 접근 권한이 필요하면 시스템 설정의 해당 화면을 열고 옆에 안내 카드를 띄웁니다. 카드의 FixDock 아이콘을 목록으로 끌어다 놓고 켜면 됩니다. 권한 이름도 이 Mac의 시스템 설정과 같게 바뀌었습니다.",
                "**설정 정리.** 권한은 설정 › 기능의 탭으로 옮겼습니다. 도구 목록 위에 설치된 도구 수를 막대로 보여 주고, 옆에 모두 설치와 모두 제거 버튼이 있습니다. 단축키, 정보, 업데이트 로그, 고급은 사이드바 맨 아래 새 \"앱\" 카테고리로 옮겼습니다.",
                "**업데이트 로그.** 설정 › 업데이트 로그에서 버전별 변경사항을 볼 수 있습니다.",
                "**고급.** 설정 › 고급에서 FixDock 설정을 파일로 내보내고 다시 가져올 수 있습니다(가져오기 전에 지금 설정을 먼저 저장하고, 끝나면 다시 시작합니다). 모든 권한 제거는 FixDock에 준 권한을 모두 초기화하고 다시 시작합니다.",
            ]
        ),
        ChangelogEntry(
            version: "1.0.5", date: "2026-11-04",
            english: [
                "**Clipboard history (new tool).** Install it from Settings › Features. Command-Shift-V opens what you copied earlier: text, pictures and files. A search field, a type menu (image, text, link, colour, file, email), a list grouped by day, and a preview with details (source app, kind, dimensions, size, path, when it was copied).",
                "**Paste it back.** Return pastes into the app you were in, Command-Return copies, ⌘K opens the actions (paste, copy, pin, show in Finder, delete), ⌘P opens the type menu, Option-P pins. Without Accessibility, Return copies and says so.",
                "**What is kept.** Pinned items stay. The rest is kept for 1, 7, 30 (default) or 90 days or forever, at most 1,000 items, and pictures up to 1 GB by default (250 MB, 5 GB or no limit in Settings). Files are kept as their location, not copied. Pictures over 50 MB or 64 megapixels are skipped.",
                "**What is not recorded.** Copies an app marks as secret or temporary, copies made in apps you exclude, and temporary files. Links are kept cleaned while the URL cleaner is on. The screenshot tool's copies are recorded with FixDock as their source.",
                "Command-Shift-V replaces \"Paste and Match Style\" while the tool is installed. Another app holding the same shortcut gets the key too.",
            ],
            korean: [
                "**클립보드 기록(새 도구).** 설정 › 기능에서 설치합니다. Command-Shift-V로 예전에 복사한 글, 그림, 파일을 엽니다. 검색창, 유형 메뉴(이미지, 텍스트, 링크, 색상, 파일, 이메일), 날짜별 목록, 미리보기와 정보(출처 앱, 종류, 치수, 크기, 경로, 복사한 시각)가 있습니다.",
                "**다시 붙여넣기.** Return은 쓰던 앱에 붙여넣고, Command-Return은 복사만 합니다. ⌘K는 동작 메뉴(붙여넣기, 복사, 고정, Finder에서 보기, 삭제), ⌘P는 유형 메뉴, Option-P는 고정입니다. 손쉬운 사용 권한이 없으면 Return은 복사만 하고 알려 줍니다.",
                "**보관.** 고정한 항목은 남습니다. 나머지는 1, 7, 30(기본), 90일 또는 계속 보관하고, 최대 1,000개, 그림은 기본 1 GB까지입니다(설정에서 250 MB, 5 GB, 제한 없음). 파일은 복사하지 않고 위치만 기억합니다. 50 MB나 6,400만 화소를 넘는 그림은 건너뜁니다.",
                "**기록하지 않는 것.** 앱이 비밀이나 임시로 표시한 복사, 제외한 앱에서 한 복사, 임시 파일입니다. 링크 정리가 켜져 있으면 정리된 링크로 남깁니다. 스크린샷 도구로 복사한 것은 출처 FixDock으로 기록됩니다.",
                "도구를 설치한 동안 Command-Shift-V는 \"서식 없이 붙여넣기\" 대신 이 창을 엽니다. 같은 단축키를 쓰는 다른 앱도 키를 함께 받습니다.",
            ]
        ),
        ChangelogEntry(
            version: "1.0.4", date: "2026-11-03",
            english: [
                "**Screenshots stay on screen as pins.** Every capture is pinned where it was taken, at its own size. The corner preview card is gone. Drag to move, drag an edge to resize. A bar under the selected pin has Save (and Save As), Copy, Share, Extract Text, Edit, QR, a handle to drag the image into other apps, Settings and Close. While a pin is selected: ⌘S save, ⇧⌘S Save As, ⌘C copy, ⌘E edit, ⌘T extract text, ⌘W or Esc close. A new capture hides the previous pin, and closing the top one brings back the one under it. \"Show preview\" is now \"Pin the capture on screen\".",
                "**Pins on the right display.** A window captured on a second display is pinned on that display.",
                "**Capture sounds.** A short focus beep when a drag starts and a shutter when a window, area or whole screen is captured. They follow the system alert volume and sound effects output. Turn them off in Settings › Screen capture.",
                "**Snap to lines.** While you drag a capture area, its corners snap to nearby horizontal and vertical lines such as window edges and table rules. Turn it off in Settings › Screen capture.",
                "**Send feedback.** Feedback moved to Settings › General, with Bug and Features & Ideas tabs. Send posts the report to the FixDock developer; Copy keeps it on this Mac. Nothing is sent until you press Send. Details are in PRIVACY.md.",
            ],
            korean: [
                "**스크린샷이 핀으로 화면에 남습니다.** 캡처하면 찍은 자리에 원래 크기로 고정됩니다. 모서리 미리보기 카드는 없어졌습니다. 끌어서 옮기고, 가장자리를 끌어 크기를 바꿉니다. 선택한 핀 아래 막대에 저장(다른 이름으로 저장), 복사, 공유, 텍스트 추출, 편집, QR, 다른 앱으로 끌어 놓는 손잡이, 설정, 닫기가 있습니다. 핀을 선택한 동안 ⌘S 저장, ⇧⌘S 다른 이름으로 저장, ⌘C 복사, ⌘E 편집, ⌘T 텍스트 추출, ⌘W나 Esc로 닫습니다. 새로 캡처하면 이전 핀은 숨고, 맨 위 핀을 닫으면 아래 핀이 다시 나옵니다. \"캡처 후 미리보기 표시\"는 \"캡처를 화면에 고정\"으로 바뀌었습니다.",
                "**핀이 맞는 디스플레이에 뜹니다.** 두 번째 디스플레이에서 창을 캡처하면 그 디스플레이에 고정됩니다.",
                "**캡처 소리.** 드래그를 시작하면 짧은 초점음이, 창·영역·전체 화면을 캡처하면 셔터음이 납니다. 시스템 알림 볼륨과 사운드 효과 출력 장치를 따릅니다. 설정 › 화면 캡처에서 끌 수 있습니다.",
                "**선 맞춤.** 캡처 영역을 드래그할 때 모서리가 창 테두리나 표 선 같은 가까운 가로·세로선에 맞춰집니다. 설정 › 화면 캡처에서 끌 수 있습니다.",
                "**피드백 보내기.** 피드백이 설정 › 일반으로 옮겨졌고 버그, 기능 및 아이디어 탭이 생겼습니다. 보내기를 누르면 FixDock 개발자에게 전달되고, 복사는 이 Mac에만 남깁니다. 보내기를 누르기 전에는 아무것도 전송하지 않습니다. 자세한 내용은 PRIVACY.md에 있습니다.",
            ]
        ),
        ChangelogEntry(
            version: "1.0.3", date: "2026-11-02",
            english: [
                "**New tool: fast Korean/English switch** (adapted from the gksdud project, MIT). Caps Lock switches the input source the moment you press it, without a wrong first letter. Install it from Settings › Features. While it is on, FixDock maps Caps Lock to F19 and points \"Select the previous input source\" at it. Both go back when you turn it off, quit or uninstall, and after a crash at the next launch.",
                "**Hold for Caps Lock.** Hold the key for half a second to switch to English and turn Caps Lock on or off (on by default).",
                "**Why no keys are heard.** While another app holds secure input (a password field, a sign-in window, Terminal's Secure Keyboard Entry), macOS hides typing from quit protection and text snippets. Their Settings pages now say so and name the app. A keyboard monitor macOS refuses to start is shown and retried.",
                "**Feedback.** Settings › About › Feedback… copies a note with a diagnostics report (versions, tools on, keyboard monitor state and recent events). Nothing is sent. Typed text and snippet contents are never included.",
                "**Screenshot preview toast.** Copy and Save show a short \"Copied!\" or \"Saved!\" at the bottom centre of the screen. Copy now copies again even after the automatic copy and keeps the preview open.",
                "**Editor tooltips.** Resting the pointer on a tool in the editor's left rail shows its name and key.",
            ],
            korean: [
                "**새 도구: 빠른 한/영 전환** (gksdud를 수정해 사용, MIT). Caps Lock을 누르는 순간 입력 소스가 바뀌어 첫 글자가 씹히지 않습니다. 설정 › 기능에서 설치합니다. 켜져 있는 동안 FixDock은 Caps Lock을 F19로 바꾸고 \"이전 입력 소스 선택\"을 그 키에 연결합니다. 끄거나 종료하거나 제거하면 둘 다 원래대로 돌아가고, 비정상 종료 뒤에는 다음 실행 때 돌려놓습니다.",
                "**길게 눌러 대문자 고정.** 키를 0.5초 누르고 있으면 영어로 바꾸고 대문자 고정을 켜거나 끕니다(기본으로 켜짐).",
                "**키가 안 들리는 이유 표시.** 다른 앱이 보안 입력을 쓰는 동안(비밀번호 칸, 로그인 창, 터미널의 보안 키보드 입력) macOS는 종료 보호와 상용구에 입력을 숨깁니다. 이제 두 도구의 설정 화면에 이 상태와 해당 앱 이름이 표시됩니다. macOS가 키보드 모니터 시작을 거부하면 표시하고 다시 시도합니다.",
                "**피드백.** 설정 › 정보 › 피드백…에서 메모와 진단 보고서(버전, 켜진 도구, 키보드 모니터 상태와 최근 이벤트)를 함께 복사합니다. 아무것도 전송하지 않으며 입력한 글자와 상용구 내용은 포함하지 않습니다.",
                "**스크린샷 미리보기 토스트.** 복사와 저장을 하면 화면 하단 중앙에 \"복사완료!\" 또는 \"저장완료!\"가 잠깐 뜹니다. 자동 복사가 된 뒤에도 복사를 다시 할 수 있고, 미리보기는 열린 채로 남습니다.",
                "**편집창 툴팁.** 편집창 왼쪽 도구 막대의 도구 위에 포인터를 잠시 올려 두면 도구 이름과 단축키가 표시됩니다.",
            ]
        ),
        ChangelogEntry(
            version: "1.0.2", date: "2026-10-31",
            english: [
                "**Scrolling capture keeps up.** Frames now come from a live stream at up to 60 a second instead of a screenshot every 120 ms, so fast scrolling no longer skips frames.",
                "**Scrolling capture recovers.** After a skipped frame the capture carries on. Scrolling back up never adds rows twice, and going back to where it stopped leaves no hole.",
                "**Sidebars stay put.** A sidebar or other fixed panel inside the area no longer breaks the capture or repeats down the image. Below the first screen it is filled with its background colour.",
                "The frame and bar around the area no longer show up in the picture, and long captures use far less memory.",
                "**Loupe sizes.** In the capture overlay, Z steps through off, regular and large (Shift-Z steps back). Large shows 21 × 21 pixels with grid lines. The loupe is on when the overlay opens; Settings › Screen capture › Screenshot can start it off.",
                "**Crosshairs.** A cross marks the centre pixel in the loupe, and thin blue lines through the pointer replace the cursor while the overlay is up.",
                "**Colour format.** C and the loupe label use the format picked in the same Settings section: HEX, HEX without #, `rgb()` or `hsl()`.",
            ],
            korean: [
                "**스크롤 캡처가 빨라졌습니다.** 120ms마다 스크린샷을 찍던 방식 대신 초당 최대 60프레임의 실시간 스트림을 써서, 빠르게 스크롤해도 프레임을 건너뛰지 않습니다.",
                "**스크롤 캡처가 끊겨도 이어집니다.** 프레임을 하나 건너뛰어도 캡처가 계속 이어집니다. 위로 되돌렸다 내려도 같은 줄이 두 번 들어가지 않고, 멈췄던 곳으로 돌아가도 빈틈이 생기지 않습니다.",
                "**사이드바가 반복되지 않습니다.** 영역 안의 사이드바나 고정된 패널 때문에 캡처가 깨지거나 이미지에 반복해서 찍히지 않습니다. 첫 화면 아래로는 그 배경색으로 채웁니다.",
                "영역 둘레의 테두리와 바가 결과 이미지에 찍히지 않고, 긴 캡처도 메모리를 훨씬 적게 씁니다.",
                "**확대경 크기.** 캡처 화면에서 Z를 누르면 끔, 보통, 크게 순서로 바뀝니다(Shift-Z는 반대 방향). 크게는 21 × 21픽셀을 격자선과 함께 보여 줍니다. 캡처 화면을 열면 확대경이 켜져 있고, 설정 › 화면 캡처 › 스크린샷에서 꺼진 상태로 시작하게 할 수 있습니다.",
                "**십자선.** 확대경 가운데 픽셀에 십자 표시가 있고, 캡처 화면이 떠 있는 동안 포인터 대신 포인터를 지나는 가는 파란 선이 표시됩니다.",
                "**색상 형식.** C 키와 확대경 라벨이 같은 설정 항목에서 고른 형식을 씁니다. HEX, # 없는 HEX, `rgb()`, `hsl()` 중에서 고릅니다.",
            ]
        ),
        ChangelogEntry(
            version: "1.0.1", date: "2026-10-31",
            english: [
                "**Updates:** FixDock now checks its own GitHub releases about once an hour and when you open the panel. When a new version is out, the menu bar icon gets a dot and the panel shows a banner. \"Download and install\" checks the download's size, SHA-256, signature and notarization, replaces the app in place and restarts it. If the new version does not start, the old one is put back.",
                "Only the notarized copy in `/Applications` updates itself. Other copies open the release page. Developer and self-built copies never check.",
                "Turn the check off in Settings › About. What is sent is in PRIVACY.md.",
                "**Homebrew:** `brew tap qaws81877/tap`, `brew trust qaws81877/tap`, then `brew install --cask fixdock`",
            ],
            korean: [
                "**업데이트:** FixDock이 약 한 시간마다, 그리고 패널을 열 때 GitHub에서 새 릴리스를 확인합니다. 새 버전이 있으면 메뉴 막대 아이콘에 점이 붙고 패널에 배너가 나옵니다. \"다운로드 후 설치\"를 누르면 크기, SHA-256, 서명, 공증을 확인한 뒤 앱을 그 자리에서 바꾸고 다시 시작합니다. 새 버전이 시작되지 않으면 이전 버전으로 되돌립니다.",
                "`/Applications`에 있는 공증된 복사본만 스스로 업데이트합니다. 다른 복사본은 릴리스 페이지를 엽니다. 개발자 빌드와 직접 빌드한 복사본은 확인하지 않습니다.",
                "설정 › 정보에서 끌 수 있습니다. 보내는 내용은 PRIVACY.md에 있습니다.",
                "**Homebrew:** `brew tap qaws81877/tap`, `brew trust qaws81877/tap`, `brew install --cask fixdock` 순서로 실행합니다.",
            ]
        ),
        ChangelogEntry(
            version: "1.0.0", date: "2026-10-30",
            english: [
                "First public release. All nine tools are in; install the ones you want from Settings › Features.",
                "Quit and close protection: Command-Q and Command-W wait for a confirmation.",
                "Cleaning mode: the keyboard is locked until Escape is pressed five times.",
                "Text snippets: a typed trigger expands into saved text.",
                "Media: images and videos compressed beside the originals, one zip or separate files.",
                "AirDrop auto-zip: photos received by AirDrop are compressed and zipped, the originals go to the Trash.",
                "Cleaner: caches, logs, leftovers and backups reviewed by category and removed after a confirmation.",
                "Screenshot: capture overlay (Control-Option-Command-4), full screen (Control-Option-Command-3), last region, loupe, colour picker, scrolling capture, preview with pin, QR and text copy, and an editor.",
                "Screen recorder: region, window or display with countdown, pause, microphone and system audio, pointer and typing tracks, a preview, and an editor with trim, zoom, overlays and MP4 or GIF export.",
                "README and onboarding describe the tools and the permission each one uses.",
                "Signed with a Developer ID, the hardened runtime and a secure timestamp, and notarized.",
            ],
            korean: [
                "첫 공개 릴리스입니다. 아홉 가지 도구가 모두 들어 있으며, 설정 › 기능에서 원하는 도구만 설치합니다.",
                "종료·닫기 보호: Command-Q와 Command-W가 확인을 기다립니다.",
                "청소 모드: Escape를 다섯 번 누를 때까지 키보드를 잠급니다.",
                "상용구: 입력한 트리거가 저장해 둔 글로 바뀝니다.",
                "미디어: 이미지와 동영상을 원본 옆에 압축하고, zip 하나나 개별 파일로 만듭니다.",
                "AirDrop 자동 압축: AirDrop으로 받은 사진을 압축해 zip으로 묶고, 원본은 휴지통으로 보냅니다.",
                "Mac 정리: 캐시, 로그, 남은 파일, 백업을 항목별로 검토하고 확인한 뒤에 지웁니다.",
                "스크린샷: 캡처 화면(Control-Option-Command-4), 전체 화면(Control-Option-Command-3), 마지막 영역, 확대경, 색상 추출, 스크롤 캡처, 고정할 수 있는 미리보기, QR과 텍스트 복사, 편집기.",
                "화면 녹화: 영역·창·디스플레이 녹화와 카운트다운, 일시 정지, 마이크와 시스템 오디오, 포인터·입력 트랙, 미리보기, 그리고 다듬기·확대·오버레이와 MP4·GIF 내보내기를 갖춘 편집기.",
                "README와 온보딩에서 도구마다 쓰는 권한을 설명합니다.",
                "Developer ID, hardened runtime, 보안 타임스탬프로 서명하고 Apple 공증을 받았습니다.",
            ]
        ),
    ]

    /// Each version's entry shows once, on the first launch that runs it or
    /// a newer one; a launch past several versions shows each of them.
    /// - lastShown: nil before this was stored (an update from an older
    ///   FixDock, which then shows only the running version).
    /// - firstInstall: onboarding is not finished. Nothing is new to this
    ///   person; the running version is stored so the next update compares.
    /// - unconfirmedUpdate: this launch is an update's new version that did
    ///   not confirm itself, so the helper may put the previous one back.
    ///   Nothing is shown or stored; the restored version finds its own.
    /// An older copy than the stored version shows nothing and keeps it, so
    /// going back and forward again does not show a version twice.
    static func whatsNew(running: SemanticVersion?, lastShown: SemanticVersion?, firstInstall: Bool,
                         unconfirmedUpdate: Bool, entries: [ChangelogEntry] = Changelog.entries) -> WhatsNew {
        guard let running, !unconfirmedUpdate else { return .nothing }
        if let lastShown, lastShown >= running { return .nothing }
        let shown = firstInstall ? [] : entries.filter { entry in
            guard let version = SemanticVersion(entry.version), version <= running else { return false }
            return lastShown.map { $0 < version } ?? (version == running)
        }
        return WhatsNew(entries: shown, record: running.description)
    }
}
