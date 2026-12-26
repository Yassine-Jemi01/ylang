# التعامل مع نظام الملفات: المجلدات والمسارات وتقسيم الأسطر

قد يحتاج برنامج الطرفية إلى فحص مجلد، أو إنشاء مجلد للمخرجات، أو نقل ملف، أو تنظيف نتيجة مؤقتة. تشغيل أوامر خارجية لهذه المهام البسيطة يضيف اعتماداً على أدوات وصياغات تختلف بين الأنظمة. يضيف YLang 2.4.0.1 مجموعة صغيرة ومتوافقة مع المنصات للتعامل مع نظام الملفات عبر std.fs.

يشرح هذا الفصل عمليات المجلدات السبع ودالتي النصوص اللتين تجعل معالجة قائمة الملفات عملية. هذه الدوال متزامنة وتبلغ عن النجاح باستخدام bool؛ ولا توفر نوعاً منظماً للاستثناءات.

## 1. افحص النوع قبل التغيير

استخدم is_file وis_dir عندما يحتاج البرنامج إلى التمييز بين ملف عادي ومجلد:

~~~ylang
import std.fs;
import std.string;

fn int main() {
    let bool file_found = fs.is_file("notes.txt");
    let bool directory_found = fs.is_dir("documents");

    print("file:", file_found);
    print("directory:", directory_found);
    return 0;
}
~~~

- fs.is_file(path: string) -> bool تعيد true عندما يشير المسار إلى ملف عادي.
- fs.is_dir(path: string) -> bool تعيد true عندما يشير المسار إلى مجلد.

تتبع الدالتان الروابط الرمزية عندما تدعم المنصة ذلك. النتيجة false لا تشرح إن كان المسار مفقوداً أو غير متاح أو يشير إلى نوع آخر من عناصر نظام الملفات. استخدم path.exists إذا كنت تحتاج فقط إلى معرفة إمكانية فحص المسار، لا إلى معرفة إن كان ملفاً أو مجلداً.

تُفسّر المسارات النسبية انطلاقاً من مجلد العمل الخاص بالعملية. لا تفترض أنها نسبية إلى ملف المصدر. في Windows تستخدم هذه الواجهات مسارات أحادية البايت؛ لذلك قد يعتمد دعم أسماء الملفات غير اللاتينية على صفحة الترميز النشطة للنظام.

## 2. أنشئ مستوى واحداً من المجلدات

~~~ylang
import std.fs;
import std.string;

fn int main() {
    let bool created = fs.create_dir("build-output");
    if (created) {
        print("directory created");
    } else {
        print("directory was not created");
    }
    return 0;
}
~~~

تحاول fs.create_dir(path: string) -> bool إنشاء مستوى واحد بالضبط من المجلدات. تعيد true عند نجاح الإنشاء. وتعيد false إذا كان الهدف موجوداً مسبقاً، أو كان المجلد الأب مفقوداً، أو فشل الإنشاء لسبب آخر.

لا تنشئ هذه الدالة المجلدات الأب المفقودة بشكل تكراري. أنشئ كل مستوى على حدة وتحقق من نتيجة كل عملية.

## 3. اعرض محتويات مجلد

~~~ylang
import std.fs;
import std.string;

fn int main() {
    let owned_string entries = fs.list_dir(".");
    let int count = string.line_count(entries);
    print("entries:", count);
    return 0;
}
~~~

تعيد fs.list_dir(path: string) -> owned_string أسماء العناصر مفصولة بمحارف السطر الجديد. تستبعد العنصرين الخاصين بالمجلد الحالي والمجلد الأب. العملية غير تكرارية؛ أي إنها تعرض المحتويات المباشرة فقط، ولا تعرض جميع العناصر الموجودة في المجلدات الفرعية.

سلوك مهم يجب معرفته:

- يعتمد الترتيب على المنصة؛ فلا تفترض أن القائمة مرتبة.
- يعيد المجلد غير الصالح أو غير القابل للقراءة نصاً فارغاً.
- لا يمكن تمثيل اسم ملف يحتوي على محرف سطر جديد دون التباس في هذه الصيغة.
- القيمة المعادة مملوكة. تُحرر ذاكرتها تلقائياً عند خروج مالكها من النطاق، إلا إذا نُقلت ملكيتها.

النتيجة الفارغة ملتبسة: قد يكون المجلد فارغاً، أو قد تكون عملية القراءة قد فشلت. لا تعيد الواجهة كائن خطأ منفصلاً لهذه العملية.

## 4. قسّم القائمة إلى أسماء منفردة

القائمة عبارة عن نص مملوك واحد، وليست مصفوفة عامة من النصوص. يضيف YLang 2.4.0.1 دالتين للتعامل مع النصوص المفصولة بأسطر:

- string.line_count(value: string) -> int تحسب عدد الأسطر. النص الفارغ يحتوي على صفر أسطر. ولا يضيف محرف السطر الجديد في النهاية سطراً فارغاً إضافياً.
- string.line_at(value: string, index: int) -> owned_string تعيد سطراً واحداً بفهرس يبدأ من الصفر. وتحافظ على بايت CR قبل LF، لذلك تحتفظ مدخلات CRLF بمحرف CR. يعيد الفهرس خارج النطاق نصاً مملوكاً فارغاً.

السطر الفارغ الصحيح يعيد أيضاً نصاً فارغاً. استخدم line_count للتحقق من الفهرس قبل استدعاء line_at.

~~~ylang
import std.fs;
import std.string;

fn int main() {
    let owned_string entries = fs.list_dir(".");
    let int count = string.line_count(entries);
    mut index: int = 0;

    while (index < count) {
        let owned_string name = string.line_at(entries, index);
        print(name);
        index = index + 1;
    }

    return 0;
}
~~~

تزور الحلقة الفهارس من 0 حتى count - 1. يعيد كل استدعاء لـ line_at نصاً مملوكاً جديداً، وتُنظف قيمة name المحلية عند نهاية نطاق جسم الحلقة.

## 5. انقل عنصراً أو أعد تسميته

توفر YLang اسمين للعملية نفسها:

- fs.move_path(source: string, destination: string) -> bool
- fs.rename(source: string, destination: string) -> bool

تنقل الدالتان ملفاً أو مجلداً أو تعيدان تسميته، وتعيدان true عند النجاح. وترفضان الوجهة إذا كانت موجودة عند إجراء الفحص. وقد تفشل عملية النقل بين وحدات تخزين مختلفة.

فحص الوجهة ليس ضماناً ذرياً لمنع الاستبدال. فقد تنشئ عملية أخرى الوجهة بين الفحص وعملية النقل. لا تستخدم هذه الواجهة كمعاملة آمنة من التزامن.

~~~ylang
import std.fs;
import std.string;

fn int main() {
    let bool moved = fs.move_path("draft.txt", "final.txt");
    if (!moved) {
        print("move failed");
        return 1;
    }
    print("move complete");
    return 0;
}
~~~

استخدم rename عندما تصف العملية إعادة تسمية ضمن المكان نفسه، واستخدم move_path عندما يكون المقصود نقل عنصر. السلوك الموثق للدالتين واحد.

## 6. احذف ملفاً أو مجلداً فارغاً

تحذف fs.remove(path: string) -> bool ملفاً أو مجلداً فارغاً. تعيد true عند النجاح وfalse عندما يتعذر إكمال العملية.

هذه الدالة غير تكرارية عمداً. لا يمكن حذف مجلد يحتوي على عناصر باستخدامها. إذا احتاج برنامجك إلى التنظيف، فاعرض المحتويات واحذفها صراحةً، وانتبه كي لا تحذف بيانات لا يملكها برنامجك.

~~~ylang
import std.fs;
import std.string;

fn int main() {
    let bool removed = fs.remove("temporary.txt");
    if (removed) {
        print("removed");
    } else {
        print("not removed");
    }
    return 0;
}
~~~

## 7. سير عمل كامل للمجلدات

ينشئ البرنامج التالي مجلداً جديداً، ويكتب ملفاً، ويعرض محتوياته، ويقرأ القائمة سطراً سطراً، ثم يحذف الملف والمجلد بعد أن يصبح فارغاً.

~~~ylang
import std.fs;
import std.string;

fn int main() {
    if (!fs.create_dir("ylang-fs-demo")) {
        print("create failed");
        return 1;
    }

    if (!fs.write_text("ylang-fs-demo/note.txt", "first line\nsecond line")) {
        print("write failed");
        return 1;
    }

    let owned_string entries = fs.list_dir("ylang-fs-demo");
    let int count = string.line_count(entries);
    mut index: int = 0;

    while (index < count) {
        let owned_string name = string.line_at(entries, index);
        print(name);
        index = index + 1;
    }

    if (!fs.remove("ylang-fs-demo/note.txt")) {
        print("file cleanup failed");
        return 1;
    }
    if (!fs.remove("ylang-fs-demo")) {
        print("directory cleanup failed");
        return 1;
    }

    return 0;
}
~~~

الناتج المتوقع عند التشغيل في بيئة نظيفة:

~~~text
note.txt
~~~

يفترض المثال أن مجلد العرض غير موجود مسبقاً. إذا توقف تشغيل سابق قبل التنظيف، افحص ذلك المجلد ونظفه قبل إعادة تشغيل المثال.

## تمرين متكامل واحد: مدير مجلد مخرجات آمن

اكتب البرنامج output_manager.yl.

المتطلبات:

1. افحص وجود مجلد باسم reports باستخدام fs.is_dir.
2. إذا لم يكن موجوداً، فأنشئه باستخدام fs.create_dir وتعامل مع نتيجة false.
3. اكتب ملفاً نصياً باسم summary.txt بداخله باستخدام fs.write_text.
4. استخدم fs.list_dir وstring.line_count لمعرفة عدد العناصر.
5. اطبع كل عنصر باستخدام حلقة ذات فهرسة تبدأ من الصفر وstring.line_at.
6. تحقق من الملف باستخدام fs.is_file.
7. احذف الملف أولاً، ثم احذف مجلد reports بعد أن يصبح فارغاً. تحقق من نتيجة bool لكل عملية.

معايير القبول:

- لا يفترض البرنامج نجاح create_dir من دون التحقق.
- لا يحاول حذف المجلد قبل حذف الملف الموجود داخله.
- يستخدم line_count كحد للحلقة ويبدأ الفهرسة من الصفر.
- لا يفترض ترتيباً معيناً لقائمة المجلد.
- لا يترك مجلد reports بعد التشغيل الناجح.

## الخلاصة

- تميّز is_file وis_dir الملفات العادية والمجلدات، وتتبعان الروابط الرمزية عند دعم المنصة.
- تنشئ create_dir مستوى واحداً فقط.
- تعيد list_dir نصاً مملوكاً غير تكراري، مفصولاً بأسطر وبترتيب يعتمد على المنصة.
- توفر line_count وline_at وصولاً بفهرسة تبدأ من الصفر إلى النصوص متعددة الأسطر؛ ويُحافظ على CR قبل LF.
- تنقل move_path وrename العناصر، لكنهما قد تفشلان بين وحدات التخزين ولا توفران منعاً ذرياً للاستبدال.
- تحذف remove الملفات أو المجلدات الفارغة فقط؛ ولا تحذف شجرة مجلدات بشكل تكراري.

للعقد الكامل للواجهة والمنصات، راجع [مواصفات اللغة](../reference/language-spec.md) و[ملاحظات صيانة 2.4.0.1](../reference/CHANGELOG-2.4.0.1.md).
