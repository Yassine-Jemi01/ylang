# أساسيات اللغة

هذا الفصل يقدم مجموعة من المفاهيم الأساسية. المرجع الإنجليزي للمواصفات هو المصدر الأدق عند الحاجة إلى تفاصيل قواعد اللغة.

## التصريحات والأنواع

تستخدم YLang تصريحات واضحة النوع:

```ylang
let int age = 16;
let float price = 12.5;
let bool enabled = true;
let string title = "Learning YLang";
```

اسم النوع يأتي قبل اسم المتغير. الأنواع الأساسية تشمل `int` و`float` و`bool` و`char` و`byte` و`string`.

لإنشاء قيمة ثابتة استخدم `let const`:

```ylang
let const int MAX_USERS = 100;
```

## الدوال

تبدأ الدالة بالكلمة `function`، وتحدد أنواع المعاملات ونوع القيمة المعادة:

```ylang
function add(int left, int right) -> int {
    return left + right;
}
```

استدعاء الدالة يكون باسمها مع القيم المطلوبة:

```ylang
let int total = add(20, 22);
```

## صياغة YLang 2.4 ضمن مسار التطوير

في مسار التطوير 2.4، أصبحت الصياغة الجديدة للدوال والتصريحات متاحة:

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

تبقى صياغة 2.3 القديمة متاحة خلال مرحلة الانتقال. هذه الإضافات جزء من نطاق 2.4 غير المنشور، وليست ضمن تعهد التوافق للإصدار المستقر 2.3.

## الشروط

```ylang
if (total == 42) {
    print("Correct");
} else {
    print("Try again");
}
```

## الحلقات

تدعم اللغة `while` و`for` و`loop()`. استخدم `break` للخروج من الحلقة و`continue` للانتقال إلى الدورة التالية.

```ylang
let int count = 0;
while (count < 3) {
    print(count);
    count++;
}
```

## المصفوفات

المصفوفات ثابتة الحجم وتحتوي عناصر من النوع نفسه:

```ylang
let int scores[] = [10, 20, 30];
print(scores[0]);
```

الوصول خارج حدود المصفوفة يؤدي إلى خطأ وقت التشغيل. لا تدعم النسخة الحالية إرجاع المصفوفات من الدوال أو المصفوفات المتداخلة.

## تابع التعلّم

- اقرأ [الأنواع والتحويلات الصريحة](types.md).
- تعرّف على [الدوال والوحدات](modules.md).
- للتدريب العملي، استخدم [YLanglings باللغة الإنجليزية](../ylanglings.md).
- راجع [مواصفات اللغة الإنجليزية](../reference/language-spec.md) لمعرفة القواعد والقيود الدقيقة.
