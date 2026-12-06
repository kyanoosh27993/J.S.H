### پاسخ‌های فنی و عملیاتی برای دستیار هوشمند «J.S.H»

#### ۱) معماری تشخیص intent فارسی
| لایه | پیاده‌سازی | مثال |
|------|-----------|-------|
| **پیش‌پردازش** | نرمال‌سازی متن (حذف فاصله اضافه، تبدیل به حروف کوچک) | "چاپ رسید ۱۰۲۴" → "چاپ رسید 1024" |
| **استخراج شماره** | regex: `\d{1,6}` | "فاکتور ۱۴۲ خلاصه" → [142] |
| **شناسایی کلیدواژه** | دیکشنری مترادف (با وزن) | {"چاپ": ["print", "pdf"], "فاکتور": ["invoice", "bill"]} |
| **fuzzy match** | الگوریتم levenhtein (آستانه 0.7) | "گارانتی گوشی اپل" → "گارانتی محصول" |
| **fallback** | درخواست تأیید کاربر | "مفهوم را متوجه نشدم. آیا منظور شما X است؟" |

#### ۲) الگوریتم resolution شماره
```dart
int resolveNumber(String query, List<int> validNumbers) {
  // 1. exact match
  if (validNumbers.contains(int.parse(query))) return int.parse(query);
  
  // 2. prefix/suffix
  var matches = validNumbers.where((n) => 
    n.toString().startsWith(query) || 
    n.toString().endsWith(query)
  ).toList();
  
  if (matches.isNotEmpty) return matches.first;
  
  // 3. fuzzy match
  matches = validNumbers.map((n) => {
    'number': n,
    'score': levenshtein(query, n.toString())
  }).where((m) => m['score'] > 0.7)
    .sortByDesc('score')
    .take(5)
    .map((m) => m['number'])
    .toList();
    
  return matches.isEmpty ? null : matches.first;
}
```

#### ۳) اتصال به روت‌ها/سرویس‌ها
```dart
// Registry pattern for actions
final actionRegistry = {
  'print_invoice': (context, id) => Navigator.push(
    context, 
    MaterialPageRoute(builder: (_) => InvoiceScreen(id))
  ),
  'pdf_warranty': (context, id) => Printing.sharePdf(
    bytes: await generateWarrantyPdf(id)
  )
};

// Dynamic action execution
Future<void> executeAction(String intent, Map params) async {
  final action = actionRegistry[intent];
  if (action != null) await action(context, params['id']);
}
```

#### ۴) ۱۵ قابلیت بهبود دستیار
1. **پیشنهاد هوشمند**: پیشنهاد بر اساس تاریخچه کاربر
2. **تایپ-او-تایپ**: تکمیل خودکار کلمات
3. **پین کردن دستورات**: دسترسی سریع به فرمان‌های پرکاربرد
4. **میان‌برهای کیبورد**: Ctrl+K برای فعال‌سازی دستیار
5. **خلاصه گزارشات**: نمایش سریع آمار کلیدی
6. **تشخیص از روی برگزیده**: فعال‌سازی با انتخاب متن
7. **پرسش‌های چندمرحله‌ای**: "فروش گوشی X را نشان بده" → "فقط فاکتورهای امسال"
8. **قالب‌بندی سریع**: "گزارش فروش را اکسل کن"
9. **یادآوری**: "به یاد داشته باش فردا گزارش ماهانه"
10. **ترجمه اصطلاحات**: "کد 123 چیست؟"
11. **پیش‌بینی**: "احتمالا نیاز به فاکتور جدیدی دارید"
12. **شبیه‌سازی**: "اگر این فاکتور حذف شود چه اتفاقی می‌افتد؟"
13. **تصحیح خودکار**: "فقطتور" → "فاکتور"
14. **پرسش‌های زمانی**: "فروش‌های دیروز را نشان بده"
15. **پشتیبانی از صدا**: (برای نسخه‌های آینده)

#### ۵) پوشش خودکار گزارشات با RBAC
```dart
// از منوهای RBAC تغذیه می‌شود
class AssistantMenuProvider {
  static List<ActionItem> getActions(UserRole role) {
    return menuItems.where((item) => 
      role.permissions.contains(item.permission)
    ).map((item) => ActionItem(
      title: item.title,
      intent: item.intent,
      keywords: item.keywords
    )).toList();
  }
}

// خودکارسازی افزودن فرم‌های جدید
void registerNewForm(FormModel form) {
  actionRegistry['print_${form.type}'] = (context, id) => 
    Navigator.push(context, MaterialPageRoute(...));
  
  // به‌روزرسانی خودکار دیکشنری مترادف
  synonymDictionary[form.title] = [form.technicalName];
}
```

این معماری با ترکیب الگوریتم‌های تشخیص intent، registry pattern برای اکشن‌ها و اتصال به سیستم RBAC، دستیار را به‌طور خودکار با افزودن قابلیت‌های جدید به‌روز می‌کند.