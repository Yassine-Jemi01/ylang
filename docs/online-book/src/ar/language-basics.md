# أساسيات اللغة

تستخدم ملفات YLang الامتداد `.yl`. يعتمد الإصدار 2.4.0 على الأنواع الصريحة، وتعريف الدوال بنوع الإرجاع أولاً، وجعل المتغيرات المحلية غير قابلة لإعادة الإسناد افتراضياً. يشرح هذا الفصل الصياغة المعتمدة في البرامج الجديدة.

## برنامج كامل

```ylang
const LIMIT: int = 100;

fn int add(left: int, right: int) {
    return left + right;
}

fn int main() {
    let start: int = 40;
    mut answer: int = add(start, 2);

    if (answer < LIMIT) {
        print("YLang 2.4:", answer);
    }
    return 0;
}
```

تكتب الدالة بالشكل `fn ReturnType name(...)`. يأتي نوع كل معامل بعد اسمه. نقطة الدخول المعتادة هي `fn int main()` أو `fn void main()`.

## المتغيرات وقابلية التغيير والثوابت

```ylang
let name: string = "YLang";  // متغير غير قابل لإعادة الإسناد
mut score: int = 10;         // متغير قابل للتغيير
const MAX_SCORE: int = 100;  // ثابت وقت الترجمة

score = score + 1;
```

- `let name: Type = value;` ينشئ متغيراً محلياً immutable.
- `mut name: Type = value;` ينشئ متغيراً محلياً قابلاً لإعادة الإسناد.
- `let mut name: Type = value;` صياغة مكافئة للتصريح mutable.
- `const NAME: Type = value;` ينشئ ثابتاً وقت الترجمة.
- يجب تحديد نوع المتغير المحلي صراحةً؛ لا يوجد استنتاج تلقائي للنوع.
- يجب تهيئة المتغير في جميع المسارات قبل قراءة قيمته.

تبقى الصيغ القديمة من 2.3 مثل `let int score = 10;` مقبولة للتوافق أثناء الانتقال، لكنها ليست الصياغة الموصى بها في البرامج الجديدة.

## الدوال

```ylang
fn bool is_positive(value: int) {
    return value > 0;
}

fn void greet(name: string) {
    print("Hello", name);
}
```

يأتي نوع الإرجاع مباشرة بعد `fn` وقبل اسم الدالة. استخدم `void` عندما لا تعيد الدالة قيمة. لا يدعم الإصدار تحميل الدوال بأكثر من تعريف للاسم نفسه.

## الشروط

لشرح تفصيلي للتعبيرات المنطقية والمقارنات واختيار الفروع، تابع إلى [الشروط والمنطق البولياني](conditions.md).


```ylang
if (score >= 90) {
    print("Excellent");
} else if (score >= 50) {
    print("Passed");
} else {
    print("Try again");
}
```

يجب أن يكون الشرط من النوع `bool`. يمكن استخدام `&&` و`||` للعمليات المنطقية ذات التقييم القصير، كما تقبل اللغة الاسمين `and` و`or`.

## الحلقات

تدعم YLang حلقات `while` و`for` بصياغة C، والحلقة غير المشروطة `loop()`:

```ylang
fn int main() {
    mut count: int = 0;
    while (count < 3) {
        print(count);
        count++;
    }

    for (mut index: int = 0; index < 3; index++) {
        print(index);
    }

    loop() {
        break;
    }
    return 0;
}
```

تخرج `break` من أقرب حلقة أو `switch`. أما `continue` فتنتقل إلى الدورة التالية من أقرب حلقة محيطة.

## switch وmatch

لشرح تفصيلي لأنواع قيم الاختيار وتسميات الحالات وسلوك الفروع والفرق بين `switch` و`match` الشاملة، تابع إلى [الاختيار بين الحالات: switch وmatch](switch-and-match.md).

تستخدم `switch` مع الأنواع الصحيحة المدعومة أو unit enums. كل فرع مستقل ولا ينتقل التنفيذ تلقائياً إلى الفرع التالي:

```ylang
switch (choice) {
    case 1:
        print("first");
        break;
    case 2:
        print("second");
        break;
    default:
        print("other");
}
```

تُقيّم قيمة الاختيار مرة واحدة. يجب أن تكون قيم `case` ثوابت وقت الترجمة من النوع نفسه. يرفض المترجم الحالات المكررة. `default` اختيارية، ولا تشترط `switch` تغطية كل القيم.

تدعم unit enums أيضاً جملة `match` الشاملة؛ يجب ذكر كل variant مرة واحدة بالضبط. راجع [مرجع Enums وMatching](../reference/ENUMS.md).

## المصفوفات والبيانات المعرفة من المستخدم

لشرح تفصيلي للتصريح والفهرسة والتعديل وفحص الحدود والفرق عن المصفوفات الديناميكية المملوكة، تابع إلى [المصفوفات ثابتة الحجم](fixed-size-arrays.md).

تستخدم المصفوفات ثابتة الحجم صياغة نوع العنصر قبل الاسم، ويستنتج طولها من القيم الابتدائية:

```ylang
let int scores[] = [10, 20, 30];
mut int samples[] = [4, 8, 12];
samples[1] = 9;
print(scores[0], samples[1]);
```

هذه الصياغة استثناء مقصود من صياغة المتغيرات العادية التي تضع الاسم قبل النوع. يفحص المترجم حدود الوصول إلى عناصر المصفوفة وقت التشغيل.

يتضمن YLang 2.4.0 أيضاً structs وunit enums وtuples و`owned_string` والمراجع المعجمية والمؤشرات الخام ذات الأنواع وواجهة محدودة `Array<int>`. لكل ميزة قيود تخص Backend والملكية. تابع إلى [مرجع Structs](../reference/STRUCTS.md) و[Enums وMatching](../reference/ENUMS.md) و[الملكية والاستعارة](../reference/OWNERSHIP-AND-BORROWING.md) و[المؤشرات الخام](../reference/POINTERS-AND-COMPOSITION.md).

## تابع التعلّم

- [أنواع البيانات والتحويلات الصريحة](types.md)
- [الدوال](functions.md)
- [الوحدات والاستيراد](modules.md)
- [الإدخال والإخراج من الطرفية](terminal-input.md)
- [مواصفات اللغة الكاملة](../reference/language-spec.md)
