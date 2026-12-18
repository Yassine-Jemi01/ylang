# أساسيات اللغة

هذا الفصل يقدم مجموعة من المفاهيم الأساسية. المرجع الإنجليزي للمواصفات هو المصدر الأدق عند الحاجة إلى تفاصيل قواعد اللغة.

## التصريحات والأنواع

تستخدم YLang تصريحات واضحة النوع:

```ylang
let age: int = 16;
let price: float = 12.5;
let enabled: bool = true;
let title: string = "Learning YLang";
```

يأتي اسم المتغير قبل نوعه في صياغة 2.4. الأنواع الأساسية تشمل `int` و`float` و`bool` و`char` و`byte` و`string`.

لإنشاء ثابت وقت الترجمة استخدم `const NAME: Type`:

```ylang
const MAX_USERS: int = 100;
```

## الدوال

تبدأ الدالة بالكلمة `fn`، ويأتي نوع الإرجاع قبل اسمها، بينما يأتي نوع كل معامل بعد اسمه:

```ylang
fn int add(left: int, right: int) {
    return left + right;
}
```

استدعاء الدالة يكون باسمها مع القيم المطلوبة:

```ylang
let int total = add(20, 22);
```

## صياغة YLang 2.4 ضمن مسار التطوير

في الإصدار المستقر 2.4.0، الصياغة الموصى بها للدوال والتصريحات هي:

```ylang
fn int add(left: int, right: int) {
    let total: int = left + right;
    return total;
}

fn int main() {
    mut score: int = 0;
    score = add(score, 42);
    return score;
}
```

- `fn ReturnType name(...)` لتعريف الدوال.
- تكتب معاملات الدالة بالشكل `name: Type`.
- `let name: Type` ينشئ متغيراً غير قابل لإعادة الإسناد.
- `mut name: Type` ينشئ متغيراً قابلاً لإعادة الإسناد.
- `const NAME: Type` ينشئ ثابتاً يجب أن تكون قيمته قابلة للتقييم أثناء الترجمة. وتبقى الصياغة القديمة `let const Type NAME` مقبولة خلال الانتقال.

تبقى صياغة 2.3 القديمة مقبولة للتوافق أثناء الانتقال، لكن الأمثلة الجديدة ينبغي أن تستخدم صياغة 2.4.

## الشروط

```ylang
if (total == 42) {
    print("Correct");
} else {
    print("Try again");
}
```

## الحلقات

تدعم اللغة `while` و`for` و`loop()`. تستخدم `break` للخروج من أقرب حلقة أو `switch`، بينما تنتقل `continue` إلى الدورة التالية من أقرب حلقة فقط.

```ylang
mut count: int = 0;
while (count < 3) {
    print(count);
    count++;
}
```

## جملة switch

تدعم YLang جملة `switch` لاختيار فرع بناءً على قيمة صحيحة أو قيمة من نوع enum:

```ylang
switch (choice) {
    case 1:
        print("الأول");
        break;
    case 2:
        print("الثاني");
        break;
    default:
        print("قيمة أخرى");
        break;
}
```

تُقيّم قيمة الاختيار مرة واحدة فقط. يجب أن تكون قيم `case` ثوابت وقت الترجمة، ولا يجوز تكرار قيمة أو كتابة أكثر من `default`. لا يوجد انتقال تلقائي بين الفروع؛ كل فرع نطاق مستقل وينتهي تلقائياً. تخرج `break` من أقرب حلقة أو `switch`، بينما تظل `continue` خاصة بأقرب حلقة. الأنواع المدعومة هي `int` و`byte` والأنواع الصحيحة المحددة حتى `u32` وenum؛ لا يدعم `switch` حالياً `u64` أو `bool` أو الأعداد العشرية أو `char` أو `chr`.

## المصفوفات

المصفوفات ثابتة الحجم وتحتوي عناصر من النوع نفسه:

```ylang
let mut int scores[] = [10, 20, 30];
print(scores[0]);
```

الوصول خارج حدود المصفوفة يؤدي إلى خطأ وقت التشغيل. لا تدعم النسخة الحالية إرجاع المصفوفات من الدوال أو المصفوفات المتداخلة.

## تابع التعلّم

- اقرأ [الأنواع والتحويلات الصريحة](types.md).
- تعرّف على [الدوال والوحدات](modules.md).
- للتدريب العملي، استخدم [YLanglings باللغة الإنجليزية](../ylanglings.md).
- راجع [مواصفات اللغة الإنجليزية](../reference/language-spec.md) لمعرفة القواعد والقيود الدقيقة.


## ميزات YLang 2.4.0 الإضافية

### الأعداد الصحيحة ثابتة العرض وعمليات البت

تدعم اللغة الأنواع `i8` و`i16` و`i32` و`i64` و`u8` و`u16` و`u32` و`u64`، إضافة إلى `byte` كاسم مكافئ لـ `u8`. التحويل بينها صريح ومتحقق من المجال؛ لا يحدث التفاف أو اقتطاع صامت. يدعم C Backend العوامل `&` و`|` و`^` و`~` والإزاحتين `<<` و`>>` مع فحص الأنواع وعدد الإزاحة.

### Unicode وchr

يبقى `char` بايتاً واحداً، أما `chr` فيمثل Unicode scalar واحداً. تستخدم `std::chr(code)` للتحويل من رقم صحيح، و`std::ord(value)` لإرجاع رقم المحرف. الطباعة تنتج UTF-8، وتدعم النصوص escapes من الشكل `\uNNNN` و`\UNNNNNNNN` مع رفض surrogate والقيم خارج المجال.

### Enums وmatch

يدعم الإصدار unit enums دون قيم payload، ويشترط `match` وجود فرع واحد لكل variant دون تكرار. يدعم `switch` أنواعاً صحيحة محددة وunit enums؛ لا يوجد fallthrough تلقائي، و`default` اختياري. راجع [مرجع Enums وMatching](../reference/ENUMS.md).

### المصفوفات والتراكيب والملكية

توجد مصفوفات ثابتة الحجم، و`struct` بحقول مسماة، وtuples موضعية غير مالكة، وواجهة ديناميكية محدودة `Array<int>` فقط. الواجهة الديناميكية مملوكة وتستخدم `move(values)` لنقل الملكية. كما يدعم C Backend `owned_string` وتنظيف القيم المالكة، مع مراجع محلية معجمية `&T` و`&mut T` ضمن قيود موثقة.

### المؤشرات الخام وunsafe

أنواع المؤشرات هي `*T` و`*mut T`، ويمكن استخدام `ptr.address_of` و`ptr.address_of_mut` و`ptr.deref` و`ptr.write` و`ptr.offset`. يجب أن تكون عمليات dereference/write/offset داخل `unsafe { ... }`. لا يوفر المؤشر فحصاً تلقائياً للعمر أو الحدود أو provenance أو aliasing.

### الوحدات وFFI

تدعم الوحدات `import std.math;` و`import std.math as maths;` و`from std.string import trim;` بالإضافة إلى المسارات النسبية. واجهة `extern "C"` تسمح باستيراد دوال C ضمن مجموعة ABI محدودة، مع خيارات الربط `--link-dir` و`--link-lib`. لا يدعم الإصدار تصدير دوال YLang إلى C أو callbacks أو variadic functions. راجع [مرجع الوحدات](../reference/MODULE-SYSTEM-SPEC.md) و[عقد FFI](../reference/FFI-SPEC.md).

راجع [مواصفات اللغة الكاملة](../reference/language-spec.md) لمعرفة جميع القواعد والحدود الدقيقة. C17 هو backend الوحيد المدعوم لتوليد الكود.
