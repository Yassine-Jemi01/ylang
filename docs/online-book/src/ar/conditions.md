# الشروط والمنطق البولياني

تتخذ البرامج قراراتها اعتماداً على البيانات. يطرح الشرط سؤالاً، وتحدد نتيجته أي كتلة من التعليمات ستُنفذ. يركز هذا الفصل على التعبيرات المنطقية واختيار الفروع؛ أما الحلقات وswitch فلهما موضوعان منفصلان.

## يجب أن يكون نوع الشرط bool

يجب أن ينتج شرط YLang قيمة من النوع bool: إما true أو false.

~~~ylang
fn int main() {
    let temperature: int = 24;
    let is_warm: bool = temperature >= 20;

    if (is_warm) {
        print("It is warm");
    } else {
        print("It is cool");
    }
    return 0;
}
~~~

أولاً، يخزن temperature القيمة 24. تنتج المقارنة temperature >= 20 قيمة منطقية، ثم تُخزّن النتيجة في is_warm. تنفذ كتلة if عندما تكون القيمة true، وإلا تنفذ كتلة else. لا تستخدم YLang عدداً مثل 1 بديلاً عن bool في الشرط.

## معاملات المقارنة

| المعامل | المعنى | المثال |
|---|---|---|
| == | يساوي | score == 100 |
| != | لا يساوي | score != 0 |
| < | أصغر من | score < 50 |
| <= | أصغر من أو يساوي | score <= 50 |
| > | أكبر من | score > 50 |
| >= | أكبر من أو يساوي | score >= 50 |

لا تخلط بين الإسناد والمقارنة: علامة المساواة الواحدة تسند قيمة، أما == فتقارن قيمتين وتنتج bool.

~~~ylang
fn int main() {
    let score: int = 75;
    print(score >= 50); // true
    print(score == 100); // false
    print(score != 0); // true
    return 0;
}
~~~

استخدم قيماً متوافقة الأنواع. لا تحوّل YLang القيم غير المتوافقة بصمت لجعل المقارنة صالحة.

## اختيار مسار باستخدام if وelse

~~~text
if (boolean_expression) {
    statements_when_true
} else {
    statements_when_false
}
~~~

يُقيّم الشرط مرة واحدة، ويُختار فرع واحد فقط.

~~~ylang
fn int main() {
    let account_balance: int = 30;
    let item_price: int = 25;

    if (account_balance >= item_price) {
        print("Purchase accepted");
    } else {
        print("Not enough money");
    }
    return 0;
}
~~~

تحدد الأقواس المعقوفة تعليمات كل فرع. كتلة else اختيارية. إذا كان الشرط false ولم توجد else، يتابع التنفيذ بعد جملة if.

## معالجة عدة احتمالات باستخدام else if

تفحص YLang سلسلة if / else if من الأعلى إلى الأسفل، وتنفذ أول فرع يكون شرطه true.

~~~ylang
fn int main() {
    let score: int = 82;

    if (score >= 90) {
        print("Excellent");
    } else if (score >= 70) {
        print("Good");
    } else if (score >= 50) {
        print("Passed");
    } else {
        print("Try again");
    }
    return 0;
}
~~~

الترتيب مهم. الدرجة 82 تحقق أيضاً الشرط score >= 50، لكن البرنامج لا يصل إليه لأن score >= 70 تحقق قبله. ضع القاعدة الأكثر تحديداً أو الأعلى أولوية أولاً.

## دمج الشروط بالمعاملات المنطقية

| المعامل | المعنى | متى تكون النتيجة true؟ |
|---|---|---|
| && أو and | AND | عندما يكون الطرفان true |
| || أو or | OR | عندما يكون طرف واحد على الأقل true |
| ! | NOT | عندما يكون التعبير false |

الكلمتان and وor بديلان عن && و||. اختر أسلوباً واحداً واستخدمه باستمرار.

~~~ylang
fn int main() {
    let age: int = 20;
    let has_ticket: bool = true;

    if (age >= 18 && has_ticket) {
        print("Entry allowed");
    } else {
        print("Entry denied");
    }
    return 0;
}
~~~

يتطلب AND أن يكون التعبيران صحيحين. أما OR فيكفيه تحقق أحدهما. ويعكس NOT القيمة المنطقية:

~~~ylang
let is_weekend: bool = false;
let is_holiday: bool = true;
if (is_weekend || is_holiday) {
    print("No classes today");
}

let is_locked: bool = false;
if (!is_locked) {
    print("The door can open");
}
~~~

استخدم الأقواس لتوضيح قاعدة مركبة:

~~~ylang
if ((age >= 18 && has_ticket) || is_guest) {
    print("Entry allowed");
}
~~~

## التقييم قصير الدارة

يستخدم المعاملان && و|| التقييم قصير الدارة:

- في A && B، إذا كانت A تساوي false، تعرف YLang أن النتيجة false وتتجاوز تقييم B.
- في A || B، إذا كانت A تساوي true، تعرف YLang أن النتيجة true وتتجاوز تقييم B.

يهم ذلك عندما يستدعي التعبير الموجود على اليمين دالة أو ينفذ عملية لها آثار جانبية. لا تفترض أن هذا التعبير سيعمل دائماً؛ فقد يتجاوزه التقييم قصير الدارة.

## اجعل القواعد المركبة واضحة

قد يكون الشرط الطويل صحيحاً لكنه صعب المراجعة. أعطِ الأجزاء المهمة أسماءً عندما تمثل مفاهيم واضحة:

~~~ylang
fn int main() {
    let age: int = 19;
    let has_permission: bool = true;
    let old_enough: bool = age >= 18;
    let may_enter: bool = old_enough && has_permission;

    if (may_enter) {
        print("Welcome");
    } else {
        print("Access denied");
    }
    return 0;
}
~~~

تشرح الأسماء القاعدة وتجعل إعادة استخدامها أسهل.

## أخطاء شائعة

- الإسناد ليس مقارنة: score = 50 يسند قيمة، أما score == 50 فيقارن.
- يجب أن يكون الشرط من النوع bool. قارن العدد صراحةً، مثل score > 0.
- قد يمنع شرط عام مبكر الوصول إلى فرع else if لاحق.
- تساعد الأقواس على توضيح تجميع التعبير المركب.
- قد يتجاوز التقييم قصير الدارة التعبير الموجود على اليمين.

## تمرين متكامل: أهلية قبول الطلب

اكتب برنامجاً كاملاً يقرر ما إذا كان يمكن قبول طلب. صرّح عن القيم التالية مع تحديد أنواعها صراحةً: age من النوع int، وorder_total من النوع int، وhas_payment_method من النوع bool، وis_blocked من النوع bool.

طبّق القواعد التالية بالترتيب:

1. إذا كان الحساب محظوراً، اطبع Order rejected: account blocked.
2. وإلا، إذا كان عمر العميل أقل من 18، اطبع Order rejected: age restriction.
3. وإلا، إذا لم توجد وسيلة دفع، اطبع Order rejected: payment required.
4. وإلا، إذا كان إجمالي الطلب أصغر من أو يساوي الصفر، اطبع Order rejected: invalid total.
5. في غير ذلك، اطبع Order accepted.

معايير القبول:
- استخدم سلسلة واحدة من if / else if / else.
- استخدم المقارنات والتعبيرات المنطقية، لا الأعلام العددية.
- حافظ على ترتيب القواعد.
- اختبر كل حالة رفض وحالة طلب مقبول واحدة.
- اشرح لماذا تظهر رسالة الحساب المحظور لعميل محظور وعمره أقل من 18.

## الخلاصة

- يجب أن ينتج كل شرط قيمة من النوع bool.
- تنتج المقارنات قيماً منطقية؛ والإسناد يختلف عن مقارنة المساواة.
- تختار if وelse if وelse فرعاً واحداً وفق ترتيب الشروط.
- تجمع && / and و|| / or و! القيم المنطقية أو تعكسها.
- يستخدم AND وOR التقييم قصير الدارة، لذلك قد يتجاوز البرنامج التعبير الموجود على اليمين.

تابع إلى فصل [الحلقات](loops.md)، أو راجع [أساسيات بنية البرنامج](language-basics.md).
