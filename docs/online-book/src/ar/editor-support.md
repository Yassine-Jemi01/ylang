# دعم المحررات

تستخدم ملفات YLang الامتداد `.yl`. توجد تكاملات المحررات الرسمية داخل مجلد `editors/` في المستودع. يبقى المترجم المرجع النهائي؛ فتمييز الصياغة بالألوان لا يعني أن البرنامج صحيح.

## المثبّت الموحد

يدعم الملف `install.sh` أنظمة Linux وmacOS. يكتشف أدوات المحررات المثبتة ويتيح اختيار محرر واحد أو جميع المحررات التي وجدها.

~~~sh
curl -fsSL https://raw.githubusercontent.com/Yassine-Jemi01/ylang/main/install.sh | bash
~~~

يدعم المثبّت Visual Studio Code وVSCodium/Code - OSS وVim وNeovim. في Linux يضبط حسابات المستخدمين الحالية ويجهز دعم Vim/Neovim للحسابات الجديدة عبر `/etc/skel`. في macOS يضبط حساب المستخدم الحالي ويستخدم مسار Homebrew افتراضياً. لا تحتاج Node.js/npm إلا عند بناء حزمة إضافة VS Code؛ أما Vim وNeovim فلا يحتاجان إليها.

لا يضبط المثبّت Zed؛ فإضافته التطويرية تحتاج إلى إعداد يدوي منفصل كما هو موضح أدناه. راجع [دليل التثبيت](https://github.com/Yassine-Jemi01/ylang/blob/main/docs/INSTALL.md) للمتطلبات والبادئات المخصصة وحل المشكلات.

## Visual Studio Code وCode - OSS

توفر إضافة YLang الرسمية (الإصدار 0.8.2):

- التعرف على ملفات `.yl`، وتلوين الصياغة، ومطابقة الأقواس، والمسافات البادئة.
- تشخيصات المترجم من `ylang check` عند فتح الملف وتعديله وحفظه. يمكن فحص محتوى المحرر غير المحفوظ دون الكتابة فوق الملف الأصلي.
- رسائل تشخيص مختصرة، مع إتاحة شرح المترجم الكامل واقتراح الإصلاح ضمن تفاصيل التشخيص.
- الإكمال التلقائي وSignature Help لواجهات `io.*` و`terminal.*` و`input.*` و`fs.*`.
- اقتراحات وتواقيع دوال نظام الملفات السبع: `list_dir` و`create_dir` و`move_path` و`rename` و`remove` و`is_file` و`is_dir`.
- اقتراحات الإدخال المطبوع مثل `input.int()` و`input.float()` و`input.string()` و`input.bool()`، مع توضيح المعامل الاختياري للنص المعروض.
- أوامر لفحص الملف الحالي وعرض قناة مخرجات YLang وبدء سير عمل المصحح المدعوم.
- إعداد افتراضي لـ Code Runner لتشغيل ملفات `.yl` عند تثبيت إضافة Code Runner.

تبحث الإضافة في `PATH` الخاص بعملية المحرر وفي المسارات الشائعة للمترجم مثل `~/.local/bin` و`/usr/local/bin` و`/opt/homebrew/bin`. اضبط `ylang.compilerPath` فقط عند استخدام مسار مخصص أو عندما يفشل الاكتشاف التلقائي.

[دليل إضافة VS Code](https://github.com/Yassine-Jemi01/ylang/tree/main/editors/vscode)

### Error Lens

إضافة Error Lens اختيارية ومن طرف ثالث. ينشر YLang تشخيصاته عبر واجهة VS Code الرسمية، ويمكن لـ Error Lens عرضها داخل السطر. لا تحتاج إليها لفحص الملفات ولا تستبدل إضافة YLang.

## Neovim

يستخدم تكامل Neovim واجهة التشخيص المدمجة ولا يحتاج إلى LSP client أو إضافة أخرى. ويوفر:

- تلوين صياغة YLang والتعرف على امتداد `.yl`.
- تشخيصات `ylang check` عند الفتح وأثناء التحرير وبعد الحفظ.
- فحص محتوى Buffer غير المحفوظ باستخدام ملف مصدر مؤقت.
- أكواد التشخيص والرسائل المختصرة وتلميحات المترجم.
- الأمرين `:YLangCheck` و`:YLangDiagnostics`.

يبحث تلقائياً في `PATH` والمسارات الشائعة. اضبط `vim.g.ylang_compiler_path` عند استخدام مسار مخصص للمترجم.

[دليل Neovim](https://github.com/Yassine-Jemi01/ylang/tree/main/editors/nvim)

## Vim

توفر حزمة Vim التعرف على امتداد `.yl` وتلوين صياغة YLang 2.4 وإعداد مسافة بادئة من أربع مسافات. لا توفر حالياً تشخيصات المترجم أو الإكمال التلقائي.

[دليل Vim](https://github.com/Yassine-Jemi01/ylang/tree/main/editors/vim)

## Zed

يتوفر دعم Zed كإضافة تطويرية داخل `editors/zed`. يستخدم Tree-sitter لتلوين الصياغة وخادم LSP خفيفاً مكتوباً بلغة Python لتشخيص الملف الحالي والإكمال وHover والانتقال إلى التعريف ورموز المستند.

تعتمد ميزات الرموز على فحص المصدر ومحدودة بالملف الحالي؛ فهي لا تستخدم جدول الرموز الدلالي الكامل للمترجم. لا يتوفر التنسيق أو إعادة التسمية أو البحث عن المراجع أو التنقل بين الملفات أو Code Actions أو تصحيح الأخطاء. الإضافة غير مثبتة بواسطة المثبّت الموحد وغير منشورة في معرض إضافات Zed.

لتجربتها، استنسخ المستودع وابنِ المترجم ثم شغّل `sh ./editors/zed/install-lsp.sh`. بعد ذلك استخدم أمر **Install Dev Extension** في Zed واختر مجلد `editors/zed` المحلي. راجع [دليل Zed](https://github.com/Yassine-Jemi01/ylang/tree/main/editors/zed) للتفاصيل والقيود.

## تحقق من صحة اللغة

تلوين المحرر ليس فحصاً من المترجم. استخدم المترجم نفسه للتحقق من البرنامج:

~~~sh
ylang check hello.yl
ylang build hello.yl -o hello
./hello
~~~

قد يلوّن المحرر ملفاً يحتوي على صياغة غير صالحة في YLang. يظل المترجم هو المرجع النهائي للصياغة والمعاني المقبولة.

## اختبارات التكامل

من جذر المستودع شغّل الاختبارات المناسبة:

~~~sh
cd editors/vscode && npm test
cd ../..
nvim --headless -u NONE +'luafile editors/nvim/tests/diagnostics.lua'
nvim --headless -u NONE +'luafile editors/nvim/tests/syntax.lua'
nvim -Nu NONE -n -es -S editors/vim/tests/smoke.vim
~~~
