# أنواع البيانات والتحويلات الصريحة

YLang لغة ثابتة الأنواع. تكتب نوع القيمة بوضوح عند التصريح عنها، ولا يحوّل المترجم الأنواع المختلفة بصمت. تستخدم الأمثلة في هذا الفصل الصياغة الموصى بها في YLang 2.4.0.

## الأنواع الأساسية

| النوع | المعنى |
|---|---|
| `int` | عدد صحيح موقّع 64-bit |
| `float` | عدد عشري 64-bit |
| `bool` | قيمة منطقية: `true` أو `false` |
| `char` | محرف من بايت واحد، موجه لـ ASCII |
| `chr` | قيمة Unicode scalar واحدة |
| `byte` / `u8` | عدد صحيح غير موقّع 8-bit |
| `string` | نص غير مالك بصيغة C string |
| `owned_string` | نص مالك بذاكرة متتبعة ضمن C Backend |
| `void` | نوع إرجاع الدالة؛ لا يستخدم كنوع متغير |

تدعم YLang أيضاً الأنواع `i8` و`i16` و`i32` و`i64` و`u16` و`u32` و`u64`. يتحقق المترجم من مجال كل نوع، ولا يسمح بالالتفاف أو الاقتطاع الصامت.

## التصريح عن المتغيرات

يأتي اسم المتغير قبل نوعه. تنشئ `let` متغيراً غير قابل لإعادة الإسناد، بينما تنشئ `mut` متغيراً قابلاً للتغيير. أما `const` فينشئ ثابتاً وقت الترجمة.

```ylang
const MAX_USERS: int = 100;

fn int main() {
    let count: int = 12;
    let ratio: float = 0.5;
    let enabled: bool = true;
    let title: string = "Learning YLang";
    mut score: int = 10;

    score = score + count;
    print(title, score, ratio, enabled, MAX_USERS);
    return 0;
}
```

يجب كتابة النوع صراحةً؛ لا يوجد استنتاج تلقائي لنوع المتغير المحلي في هذا الإصدار. يجب تهيئة المتغير في جميع المسارات قبل قراءة قيمته.

### استثناء صياغة المصفوفات ثابتة الحجم

تحتفظ المصفوفات ثابتة الحجم بصياغة نوع العنصر قبل الاسم:

```ylang
let int scores[] = [10, 20, 30];
mut int samples[] = [4, 8, 12];
print(scores[0]);
samples[1] = 9;
```

يستنتج المترجم طول المصفوفة من القيم الابتدائية، ويفحص حدود الفهرسة وقت التشغيل. تختلف هذه الصياغة عمداً عن تصريح المتغير العادي مثل `let score: int`.

## التحويلات الصريحة

لا تحوّل YLang الأنواع العددية تلقائياً. استخدم الدوال الموثقة:

- `to_float(integer)` يحوّل `int` إلى `float`.
- `to_int(value)` يحذف الجزء الكسري من `float` باتجاه الصفر. القيم غير المنتهية أو الخارجة عن مجال `int` تسبب خطأ وقت التشغيل.
- `to_string(value)` يحوّل القيم المدعومة إلى نص.
- `string.is_int(text)` يتحقق من أن النص كاملاً يمثل عدداً صحيحاً موقّعاً بالعشري.
- `string.parse_int(text)` يحلل النص الصحيح؛ النص غير الصالح أو الخارج عن المجال يسبب خطأ وقت التشغيل.

للأعداد ثابتة العرض استخدم تحويلات صريحة مثل `i16(value)` أو `u32(value)` أو `byte(value)`. إذا كانت القيمة خارج مجال النوع الهدف، يحدث خطأ وقت التشغيل بدلاً من الالتفاف.

```ylang
fn int main() {
    let price: float = 12.9;
    let whole: int = to_int(price);
    let small: i16 = i16(whole);
    print(whole, small);
    return 0;
}
```

قيمة `whole` هي `12`؛ لأن `to_int` يحذف الجزء الكسري باتجاه الصفر ولا يقرّب إلى أقرب عدد.

## Unicode: الفرق بين `char` و`chr`

يخزن `char` بايتاً واحداً، وهو موجه لمحارف ASCII. أما `chr` فيمثل قيمة Unicode scalar واحدة من U+0000 إلى U+10FFFF باستثناء قيم surrogate.

- `std::chr(code)` يتحقق من رقم المحرف ويعيد قيمة من النوع `chr`.
- `std::ord(value)` يعيد رقم Unicode الخاص بقيمة `chr`.
- تطبع `chr` بترميز UTF-8.
- تدعم النصوص وf-strings التسلسلين `\uNNNN` و`\UNNNNNNNN`.

هذه الدوال مدمجة في المترجم وبيئة التشغيل ولا تحتاج إلى استيراد وحدة مصدر.

## Tuples

هي تراكيب موضعية غير مالكة تحتوي من عنصرين إلى 64 عنصراً. يمكن تداخلها وتمريرها وإرجاعها من الدوال وتخزينها في المصفوفات ثابتة الحجم ومقارنتها بنيوياً إذا كانت عناصرها قابلة للمقارنة.

```ylang
fn int sum_pair(pair: (int, int)) {
    return pair.0 + pair.1;
}

fn int main() {
    mut pair: (int, int) = (10, 20);
    pair.0 = 12;
    print(sum_pair(pair));
    return 0;
}
```

يكون الوصول عبر أعضاء رقمية مثل `.0` و`.1`. لا يمكن تعديل عنصر إلا إذا كان المتغير الجذري معلناً باستخدام `mut`. لا تقبل tuples قيماً مستعارة أو قيماً مالكة مثل `owned_string` و`Array<int>`. لا يدعم الإصدار destructuring أو تنظيف الملكية داخل التراكيب.

## الملكية والمراجع والمؤشرات

يدعم C Backend النوع `owned_string` والتنظيف التلقائي للذاكرة. تنشئ `string.own(text)` نسخة مملوكة، وتنقل `move(value)` الملكية وتجعل المتغير المصدر غير متاح إلى أن تتم تهيئته مجدداً.

```ylang
fn int main() {
    let original: string = "YLang";
    let first: owned_string = string.own(original);
    let second: owned_string = owned_string.concat(first, " 2.4");
    let transferred: owned_string = move(second);
    print(first, transferred);
    return 0;
}
```

يدعم الإصدار أيضاً المراجع المعجمية `&T` المشتركة و`&mut T` الحصرية ضمن قيود محافظة. لا يمكن إرجاع المراجع أو تخزينها في globals أو aggregates، ولا يوجد تحليل لعمر المرجع اعتماداً على آخر استخدام. راجع [عقد الملكية والاستعارة](../reference/OWNERSHIP-AND-BORROWING.md).

المؤشرات الخام تستخدم `*T` و`*mut T`. تشمل الواجهة `ptr.address_of` و`ptr.address_of_mut` و`ptr.deref` و`ptr.write` و`ptr.offset`. يجب تنفيذ dereference وwrite وoffset داخل كتلة `unsafe { ... }`. المؤشرات لا تملك الذاكرة ولا تحصل على فحص تلقائي للعمر أو الحدود أو المحاذاة أو provenance أو aliasing. راجع [مرجع المؤشرات](../reference/POINTERS-AND-COMPOSITION.md).

## المصفوفات الديناميكية المالكة

واجهة المصفوفات الديناميكية في هذا الإصدار محدودة بالنوع `Array<int>` فقط؛ وليست دعماً عاماً لـ `Array<T>`.

```ylang
fn int main() {
    mut values: Array<int> = array.new(4);
    array.push(values, 12);
    array.push(values, 24);
    print(array.length(values));
    print(array.get(values, 1));
    array.free(values);
    return 0;
}
```

الدوال المتاحة هي `array.new` و`array.push` و`array.get` و`array.set` و`array.resize` و`array.length` و`array.free`. المصفوفة move-only؛ استخدم `move(values)` لنقل الملكية. تتطلب عمليات تغيير المحتوى متغيراً معلناً بـ `mut`. تُفحص المقابض والفهارس، وتُهيّأ العناصر الجديدة بالصفر عند استخدام `resize`. لا يدعم الإصدار `Array<float>` أو slices أو المصفوفات الديناميكية المتداخلة أو حقول aggregates أو الفهرسة بصيغة `values[index]`.

## ميزات غير مدعومة

النوعان `Option<T>` و`Result<T, E>`، والأنواع العامة generics، وtraits، وكتل `impl`، ونظام المجموعات الديناميكية العام ليست ميزات متاحة في YLang 2.4.0. راجع [مواصفات اللغة الكاملة](../reference/language-spec.md) لمعرفة عقد الإصدار.

## تدريب

1. صرّح عن عدد صحيح immutable وآخر mutable، ثم حاول إعادة إسناد كليهما.
2. حوّل `float` إلى `int` ولاحظ الحذف باتجاه الصفر.
3. استخدم `string.is_int` للتحقق من النص قبل استدعاء `string.parse_int`.
4. اقرأ سطراً باستخدام `terminal.read_line` ولاحظ أن نوعه `owned_string` وليس `string` العادي.
