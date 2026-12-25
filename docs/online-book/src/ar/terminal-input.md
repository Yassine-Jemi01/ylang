# الإدخال والإخراج من الطرفية

تستخدم YLang مساحة الأسماء المدمجة `terminal.*` لقراءة مدخلات المستخدم بشكل متزامن في برامج الطرفية. لا توجد صيغة مستقلة مثل `input(...)` في Python أو stream باسم `cin` مثل C++.

## قراءة سطر نصي

```ylang
fn int main() {
    let name: owned_string = terminal.read_line("What is your name? ");
    print("Hello", name);
    return 0;
}
```

تطبع `terminal.read_line(prompt)` نص السؤال وتفرغه إلى الطرفية، ثم تنتظر قراءة سطر من standard input، وتحذف نهاية السطر، وتعيد قيمة من النوع `owned_string`. لذلك نصرّح عن نوع المتغير بوضوح كما في المثال. تُحرر الذاكرة المالكة تلقائياً عند انتهاء النطاق.

عند الوصول إلى نهاية الإدخال EOF، تعيد `read_line` نصاً مالكاً فارغاً. إذا كان النص الفارغ جواباً صالحاً في برنامجك، فعليك تحديد طريقة التعامل مع EOF بشكل منفصل.

## قراءة عدد أو قيمة منطقية

استخدم دالة القراءة المناسبة عندما تعرف النوع الذي تحتاجه:

```ylang
fn int main() {
    let age: int = terminal.read_int("Age: ");
    let temperature: float = terminal.read_float("Temperature: ");
    let confirmed: bool = terminal.read_bool("Continue? (yes/no): ");

    print(age, temperature, confirmed);
    return 0;
}
```

- `terminal.read_int(prompt)` تحلل عدداً صحيحاً موقّعاً من 64-bit بصيغة عشرية.
- `terminal.read_float(prompt)` تحلل قيمة عشرية منتهية.
- `terminal.read_bool(prompt)` تقبل `true` و`false` و`yes` و`no` و`1` و`0`.

الإدخال العددي أو المنطقي غير الصالح، وتجاوز مجال العدد الصحيح، والقيم العشرية غير المنتهية تسبب خطأ وقت التشغيل مع رمز خروج 70. هذه الدوال لا تعيد قيمة اختيارية ولا كائناً منفصلاً للأخطاء.

## طباعة المخرجات

```ylang
fn int main() {
    terminal.write("Loading...");
    terminal.write_line(" done");
    return 0;
}
```

تكتب `terminal.write` النص دون سطر جديد، بينما تضيف `terminal.write_line` نهاية سطر. كلتاهما تفرغان stdout وتعيدان قيمة منطقية لحالة الكتابة. تطبع `terminal.clear()` تسلسل مسح الشاشة، وتتحقق `terminal.is_interactive()` مما إذا كان stdin متصلاً بطرفية تفاعلية.

## الفرق بين قراءة الأسطر وقراءة المفاتيح

دوال `terminal.*` متزامنة وتقرأ سطراً كاملاً. لا تقرأ ضغطة مفتاح منفردة، ولا تخفي إدخال كلمات المرور، ولا تفعّل raw mode. لتنسيق ANSI استخدم [std.ansi](ansi.md). وللقراءة الخام للمفاتيح وأبعاد الطرفية وإدارة جلسة TUI استخدم [واجهة TUI](tui.md).

## ملخص الدوال

| الدالة | نوع النتيجة |
|---|---|
| `terminal.read_line(prompt)` | `owned_string` |
| `terminal.read_int(prompt)` | `int` |
| `terminal.read_float(prompt)` | `float` |
| `terminal.read_bool(prompt)` | `bool` |
| `terminal.write(text)` | `bool` |
| `terminal.write_line(text)` | `bool` |
| `terminal.clear()` | `bool` |
| `terminal.is_interactive()` | `bool` |

توفر بيئة تشغيل YLang هذه الدوال ولا تحتاج إلى حزمة خارجية. راجع [مرجع الطرفية](../reference/TERMINAL.md) لمعرفة تفاصيل السلوك.


## واجهة الإدخال المختصرة

توفّر YLang أيضاً مساحة الأسماء المدمجة `input.*` بصيغة مختصرة شبيهة بـ Python، وتستخدم قارئ الطرفية نفسه:

- `input.int()` أو `input.int(prompt)` لقراءة `int`.
- `input.float()` أو `input.float(prompt)` لقراءة `float`.
- `input.string()` أو `input.string(prompt)` لقراءة `owned_string`.
- `input.bool()` أو `input.bool(prompt)` لقراءة `bool`.

النص المعروض اختياري في جميع هذه الدوال. مثال: `let age: int = input.int();` أو `let age: int = input.int("كم عمرك؟ ");`. تبقى دوال `terminal.read_*` مدعومة للتوافق مع البرامج القديمة.
