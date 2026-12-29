#!/usr/bin/env python3
"""Rewrites lib/l10n.dart: keeps the existing translations, applies the
changes below, and checks that every language has every key.

Run from the project root:  python3 tool/gen_l10n.py
"""
import json
import pathlib
import re

root = pathlib.Path(__file__).resolve().parent.parent
path = root / "lib/l10n.dart"
LANGS = ["en", "pt", "es", "zh", "ja", "hi"]

# ---- read the current file ----
src = path.read_text()
strings = {}
cur = None
for line in src.splitlines():
    m = re.match(r"^  '(\w+)': \{$", line)
    if m:
        cur = m.group(1)
        strings[cur] = {}
        continue
    m = re.match(r'^    \'(\w+)\': (".*"),$', line)
    if m and cur:
        strings[cur][m.group(1)] = json.loads(m.group(2))

# ---- keys that no longer exist ----
DROP = """getSupport yourName whichMachine problem startBtn needNameMachine setupQ
setupVideo1 setupVideoN needHelp enterNameFirst dataSheet saveShare open yourCode
codeCopied otherMachine cameraSource srcPhone srcGlasses srcDisplay glassesChecking
glassesDetected glassesNoneTitle glassesNoneMsg glassesUnsupportedMsg
glassesConnectTitle glassesConnectMsg connectBtn usePhoneBtn useThese
glassesMismatchTitle glassesMismatchMsg glassesStarting glassesNoPermission
glassesLiveMsg glassesFallback glassesLost usePhoneCam useGlasses onGlasses""".split()

# ---- new or reworded text (key -> one string per language, LANGS order) ----
SET = {
    "thanks": ["Thank you for using HelpLivoo.", "Obrigado por usar o HelpLivoo.",
               "Gracias por usar HelpLivoo.", "感谢您使用 HelpLivoo。",
               "HelpLivoo をご利用いただきありがとうございました。",
               "HelpLivoo इस्तेमाल करने के लिए धन्यवाद।"],
    "privacy": ["Your camera and microphone are shared only with the expert during this call.",
                "Sua câmera e seu microfone são compartilhados apenas com o especialista durante esta chamada.",
                "Su cámara y su micrófono solo se comparten con el experto durante esta llamada.",
                "您的摄像头和麦克风仅在本次通话中与专家共享。",
                "カメラとマイクは、この通話中のみ担当者と共有されます。",
                "आपका कैमरा और माइक्रोफ़ोन सिर्फ़ इस कॉल के दौरान विशेषज्ञ के साथ शेयर होते हैं।"],
    "waitingMsg": ["Connecting you to your expert…", "Conectando você ao especialista…",
                   "Conectándole con el experto…", "正在为您连接专家…",
                   "担当者に接続しています…", "आपको विशेषज्ञ से जोड़ा जा रहा है…"],
    "waitingTech": ["Connecting to your expert", "Conectando ao especialista",
                    "Conectando con el experto", "正在连接专家", "担当者に接続中",
                    "विशेषज्ञ से जोड़ा जा रहा है"],
    "frozenCustomer": ["Your expert paused the picture. You can lower your phone.",
                       "O especialista pausou a imagem. Você pode abaixar o celular.",
                       "El experto pausó la imagen. Puede bajar el teléfono.",
                       "专家已暂停画面。您可以放下手机。",
                       "担当者が映像を一時停止しました。スマートフォンを下ろしても大丈夫です。",
                       "विशेषज्ञ ने तस्वीर रोक दी है। आप फ़ोन नीचे कर सकते हैं।"],
    "joinTitle": ["{n} is ready to help you", "{n} está pronto para ajudar você",
                  "{n} está listo para ayudarle", "{n} 已准备好为您提供帮助",
                  "{n}がお手伝いします", "{n} आपकी मदद के लिए तैयार हैं"],
    "joinTitleNoName": ["Your expert is ready to help you",
                        "Seu especialista está pronto para ajudar você",
                        "Su experto está listo para ayudarle", "您的专家已准备好为您提供帮助",
                        "担当者がお手伝いします", "आपके विशेषज्ञ आपकी मदद के लिए तैयार हैं"],
    "joinIntro": ["Point your phone camera at the problem. Your expert will see what you see and guide you step by step.",
                  "Aponte a câmera do seu celular para o problema. O especialista verá o mesmo que você e vai orientar você passo a passo.",
                  "Apunte la cámara de su teléfono al problema. El experto verá lo mismo que usted y le guiará paso a paso.",
                  "将手机摄像头对准问题所在。专家会看到您所看到的画面，并一步一步指导您。",
                  "スマートフォンのカメラを問題の箇所に向けてください。担当者はあなたと同じ映像を見ながら、一つずつ案内します。",
                  "अपने फ़ोन का कैमरा समस्या की ओर करें। विशेषज्ञ वही देखेंगे जो आप देख रहे हैं और आपको कदम-दर-कदम बताएँगे।"],
    "enterCode": ["Support code", "Código de suporte", "Código de soporte", "支持代码",
                  "サポートコード", "सपोर्ट कोड"],
    "yourNameOnly": ["Your name", "Seu nome", "Su nombre", "您的姓名", "お名前", "आपका नाम"],
    "joinBtn": ["Allow camera and join", "Permitir câmera e entrar",
                "Permitir cámara y unirse", "允许使用摄像头并加入", "カメラを許可して参加",
                "कैमरा की अनुमति दें और जुड़ें"],
    "noInstall": ["No app needed. Your camera is shared only during this call.",
                  "Não é preciso instalar nenhum app. Sua câmera só é compartilhada durante esta chamada.",
                  "No necesita instalar ninguna app. Su cámara solo se comparte durante esta llamada.",
                  "无需安装任何应用。您的摄像头仅在本次通话中共享。",
                  "アプリのインストールは不要です。カメラはこの通話中のみ共有されます。",
                  "कोई ऐप इंस्टॉल करने की ज़रूरत नहीं। आपका कैमरा सिर्फ़ इस कॉल के दौरान शेयर होगा।"],
    "errNotFound": ["This code was not found. Check the code with your expert.",
                    "Código não encontrado. Confira o código com o seu especialista.",
                    "No se encontró este código. Confirme el código con su experto.",
                    "未找到此代码。请与您的专家核对代码。",
                    "このコードは見つかりません。担当者にコードをご確認ください。",
                    "यह कोड नहीं मिला। अपने विशेषज्ञ से कोड जाँच लें।"],
    "errExpired": ["This link has expired. Ask your expert for a new one.",
                   "Este link expirou. Peça um novo ao seu especialista.",
                   "Este enlace ha caducado. Pida uno nuevo a su experto.",
                   "此链接已过期。请向您的专家索取新链接。",
                   "このリンクは期限切れです。担当者に新しいリンクを依頼してください。",
                   "यह लिंक समाप्त हो गया है। अपने विशेषज्ञ से नया लिंक माँगें।"],
    "errTaken": ["Someone has already joined with this code. Ask your expert for a new one.",
                 "Alguém já entrou com este código. Peça um novo ao seu especialista.",
                 "Alguien ya se unió con este código. Pida uno nuevo a su experto.",
                 "已有人使用此代码加入。请向您的专家索取新代码。",
                 "このコードはすでに使用されています。担当者に新しいコードを依頼してください。",
                 "इस कोड से कोई पहले ही जुड़ चुका है। अपने विशेषज्ञ से नया कोड माँगें।"],
    "errNetwork": ["No connection to the server. Check your internet and try again.",
                   "Sem conexão com o servidor. Verifique sua internet e tente novamente.",
                   "Sin conexión con el servidor. Revise su internet e inténtelo de nuevo.",
                   "无法连接服务器。请检查网络后重试。",
                   "サーバーに接続できません。インターネット接続を確認して、もう一度お試しください。",
                   "सर्वर से कनेक्शन नहीं हो पाया। इंटरनेट जाँचें और फिर कोशिश करें।"],
    "needName": ["Please enter your name.", "Digite seu nome.", "Escriba su nombre.",
                 "请输入您的姓名。", "お名前を入力してください。", "कृपया अपना नाम लिखें।"],
    "needCode": ["Please enter the 6-digit code.", "Digite o código de 6 dígitos.",
                 "Escriba el código de 6 dígitos.", "请输入 6 位数代码。",
                 "6桁のコードを入力してください。", "कृपया 6 अंकों का कोड लिखें।"],
}

for lang in LANGS:
    for k in DROP:
        strings[lang].pop(k, None)
    for k, vals in SET.items():
        assert len(vals) == len(LANGS), k
        strings[lang][k] = vals[LANGS.index(lang)]

keys = list(strings["en"].keys())
for lang in LANGS:
    missing = [k for k in keys if k not in strings[lang]]
    extra = [k for k in strings[lang] if k not in keys]
    assert not missing and not extra, (lang, missing, extra)

out = ["// Screen text for the customer's chosen language.",
       "// Generated by tool/gen_l10n.py - edit the wording there; keep every language complete.",
       "", "const _strings = <String, Map<String, String>>{"]
for lang in LANGS:
    out.append(f"  '{lang}': {{")
    for k in keys:
        out.append(f"    '{k}': {json.dumps(strings[lang][k], ensure_ascii=False)},")
    out.append("  },")
out += ["};", "",
        "/// Looks up [key] in [lang] (falls back to English). Placeholders such as",
        "/// {n} are filled from [args].",
        "String tr(String? lang, String key, [Map<String, String> args = const {}]) {",
        "  var s = _strings[lang]?[key] ?? _strings['en']![key] ?? key;",
        "  args.forEach((k, v) => s = s.replaceAll('{$k}', v));",
        "  return s;",
        "}", ""]
path.write_text("\n".join(out))
print(f"{len(keys)} keys x {len(LANGS)} languages")
