/// طراح قالب چاپ (v0.14.0) — صفحه «تنظیمات فرم‌ها و چاپ»
///
/// سه تب کاری مثل ورد:
///  ۱) سربرگ و متن‌ها — تایپ آزاد (تعهدات، سربرگ، متن‌های دیگر) با
///     اندازه فونت/بولد/چینش؛ هر متن یک جزء قابل‌جانمایی است
///  ۲) بوم جانمایی — پیش‌نمایش صفحه با درگ‌کردن اجزا (لوگو، مهر، امضاها،
///     تاریخ، فیلدها، جدول اقلام) و پنل مشخصات جزء انتخاب‌شده
///  ۳) اقلام جدول — انتخاب اینکه کدام لیست‌ها کجا چاپ شوند و چه ستون‌هایی داشته باشند
library;

import 'package:flutter/material.dart';
import '../../core/services/export_saver.dart';
import 'package:flutter/services.dart';

import '../../core/models.dart';
import '../../core/repos.dart';
import '../../core/services/docx_template_service.dart';
import '../../core/services/doc_print_service.dart';
import '../../core/services/print_targets.dart';
import '../../core/services/print_form_service.dart';
import '../../core/services/shop_settings_service.dart';
import '../../core/services/pdf_service.dart';
import '../../core/services/attach_service.dart';
import 'dart:async';
import 'dart:io';
import '../../core/theme/theme_config.dart';
import '../../core/utils.dart';
import '../../shared/widgets/app_text.dart';

class PrintFormsPage extends StatefulWidget {
  const PrintFormsPage({super.key});

  /// v3.8.1 — در تست‌های widget، تایمر/watcher واقعی پوشه باید خاموش باشد
  /// (تایمر معلق، ناوری‌نواخت flutter_test را می‌شکند)؛ در اجرای واقعی روشن.
  @visibleForTesting
  static bool watcherEnabled = true;

  @override
  State<PrintFormsPage> createState() => _PrintFormsPageState();
}

// PKG-P6b (فاز ۶ تکمیلی) — تب‌ها با کنترلر صریح مدیریت می‌شوند تا متغیر
// tab (و دکمه «جانمایی در بوم» تب متن‌ها) واقعاً تب را عوض کند؛ قبلاً
// DefaultTabController مستقل بود و tab هرگز خوانده نمی‌شد (باگ UI واقعی)
class _PrintFormsPageState extends State<PrintFormsPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtl;
  String formKey = 'intake';
  // v3.8 (فاز ۶) — کاغذ انتخابی برای «بازخوانی از ورد» (پیش‌فرض A4)
  PrintFormat? selectedPaper;
  PrintFormTemplate? t;
  bool loading = true;
  bool isCustom = false; // v0.14.3 — آیا قالب ذخیره‌شده شخصی است یا پیش‌فرض ورد
  String? selectedId;
  int tab = 0;
  // v3.8.1 (فاز ۸) — تماشای زنده پوشه قالب‌ها: «لحظه‌ای» بند د —
  // به‌محض ذخیره فایل در Word، بوم خودکار تازه می‌شود (بدون کلیک)
  StreamSubscription<FileSystemEvent>? _dirWatch;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _tabCtl = TabController(length: 3, vsync: this, initialIndex: tab);
    _tabCtl.addListener(() {
      if (!mounted) return;
      if (_tabCtl.index != tab) setState(() => tab = _tabCtl.index);
    });
    _load();
    _startWatch();
  }

  Future<void> _startWatch() async {
    if (!PrintFormsPage.watcherEnabled) return;
    try {
      final root = await DocxTemplateService.templatesRoot();
      if (!mounted) return;
      _dirWatch = Directory(root).watch(recursive: true).listen((_) {
        // تغییرات سریع Word (چند event در هر ذخیره) — debounce نیم‌ثانیه
        _debounce?.cancel();
        // v3.8.1 — پس از dispose تایمر جدید ساخته نمی‌شود (تایمر معلق نمی‌ماند)
        if (!mounted) return;
        _debounce = Timer(const Duration(milliseconds: 500), () {
          if (mounted) _load(silent: true);
        });
      });
    } catch (_) {
      // تماشای پوشه اختیاری است — دکمه «بازخوانی از ورد» همیشه هست
    }
  }

  @override
  @override
  void dispose() {
    // R6-UI-006 — همهٔ controllerهای کش‌شده آزاد می‌شوند
    for (final c in _fieldCtrls.values) {
      c.dispose();
    }
    _fieldCtrls.clear();
    _dirWatch?.cancel();
    _debounce?.cancel();
    _tabCtl.dispose();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) setState(() => loading = true);
    // v3.8 (فاز ۶) — بند د: بوم همیشه از آخرین فایل ورد ساخته می‌شود.
    // اگر فایل ورد نبود، ابتدا ساخته می‌شود (exportOne)؛ سپس parseDocx
    // بلوک‌های بوم را از روی همان فایل می‌سازد — قالب دیتابیسی از UI بوم
    // حذف شد (طبق دستور صاحب برنامه: «قالب‌ها را کلا حذف کن و هر دفعه از
    // فایل ورد باز کن و در بوم نمایش بده»).
    try {
      var fmt = PrintFormat.a4;
      if (selectedPaper != null) fmt = selectedPaper!;
      final path = await DocxTemplateService.docxPath(formKey, fmt);
      if (!File(path).existsSync()) {
        await DocxTemplateService.exportAll();
      }
      final bytes = await File(await DocxTemplateService.docxPath(formKey, fmt))
          .readAsBytes();
      t = _templateFromDocx(bytes);
      isCustom = false;
    } catch (_) {
      if (silent && t != null) {
        // بازخوانی زنده ناموفق — بوم فعلی حفظ می‌شود (پرش نکند)
        return;
      }
      // پشتیبان امن: قالب داخلی فقط اگر فایل ورد رندر نشد
      t = PrintFormService.defaultTemplate(formKey);
      isCustom = false;
    }
    if (!mounted) return;
    setState(() {
      loading = false;
      selectedId = null;
    });
  }

  /// v3.8 (فاز ۶) — ساخت قالب بوم از روی فایل ورد (وفادار به همان فایل):
  /// پاراگراف‌ها به ترتیب سند؛ خط‌های جدول به جدول؛ توکن‌ها باقی می‌مانند.
  PrintFormTemplate? _templateFromDocx(List<int> docxBytes) {
    try {
      final elements = DocxTemplateService.parseDocx(docxBytes);
      final blocks = <PrintBlock>[];
      var y = 4.0;
      for (final el in elements) {
        if (el is DocxPara) {
          final text = el.text.trim();
          if (text.isEmpty) {
            y += 4;
            continue;
          }
          blocks.add(PrintBlock(
            id: 'w${blocks.length}',
            type: 'label',
            x: 4,
            y: y,
            value: text,
          ));
          y += 7;
        } else if (el is DocxTable) {
          for (final row in el.rows) {
            blocks.add(PrintBlock(
              id: 'w${blocks.length}',
              type: 'label',
              x: 4,
              y: y,
              value: row.join(' | '),
            ));
            y += 6;
          }
          y += 3;
        } else if (el is DocxSpacer) {
          y += 5;
        }
      }
      return PrintFormTemplate(
          formKey: formKey,
          page: (selectedPaper ?? PrintFormat.a4).key,
          blocks: blocks);
    } catch (_) {
      return null;
    }
  }

  /// v3.8 (فاز ۶) — دکمه «بازخوانی از ورد»: بوم با آخرین وضعیت فایل ورد
  /// تازه می‌شود (همان رفع بند «تغییرات ورد آنلاین در بوم اعمال نمی‌شود»)
  Future<void> _reloadFromWord() => _load();

  Future<void> _save() async {
    if (t == null) return;
    await PrintFormService.save(t!);
    // v3.7 بند ۵ — همگامی بوم↔ورد: تغییرات بوم دقیقاً در فایل ورد همان
    // قالب هم اعمال می‌شود تا چاپ همیشه از آخرین نسخه هر دو سمت باشد
    try {
      await DocxTemplateService.exportOne(formKey);
    } catch (_) {}
    if (!mounted) return;
    setState(() => isCustom = true);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content:
            Text('قالب چاپ ذخیره شد — از این پس با همین جانمایی چاپ می‌شود')));
  }

  /// v0.14.3 — حذف قالب شخصی و بازگشت به پیش‌فرض ورد
  Future<void> _resetToDefault() async {
    await PrintFormService.remove(formKey);
    _load();
  }

  PrintBlock? get _sel {
    if (t == null || selectedId == null) return null;
    for (final b in t!.blocks) {
      if (b.id == selectedId) return b;
    }
    return null;
  }

  void _touch() => setState(() {});

  void _addBlock(String type) {
    if (t == null) return;
    final b = PrintBlock(
      id: 'b${DateTime.now().millisecondsSinceEpoch}',
      type: type,
      y: (5 + t!.blocks.length * 4) % 90,
      value: type == 'field' || type == 'lfield'
          ? PrintFormService.fieldCatalog[formKey]!.keys.first
          : '',
    );
    if (type == 'lfield') b.label = 'برچسب';
    setState(() {
      t!.blocks.add(b);
      selectedId = b.id;
    });
  }

  void _deleteSelected() {
    if (t == null || selectedId == null) return;
    setState(() {
      t!.blocks.removeWhere((b) => b.id == selectedId);
      selectedId = null;
    });
  }

  // ── چاپ آزمایشی با داده نمونه — v3.8 (فاز ۶): همیشه از خود فایل ورد ──
  // v3.8.1 (فاز ۸): دیالوگ پیشرفت — دکمه هرگز «مرده» حس نمی‌شود و رندر در
  // isolate جدا است (UI حتی با سند سنگین قفل نمی‌شود)
  Future<void> _testPrint() async {
    BuildContext? dlgCtx;
    try {
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (c) {
          dlgCtx = c;
          return Directionality(
            textDirection: TextDirection.rtl,
            child: const AlertDialog(
              content: Row(mainAxisSize: MainAxisSize.min, children: [
                CircularProgressIndicator(),
                SizedBox(width: 16),
                Flexible(child: Text('در حال ساخت PDF از فایل ورد…')),
              ]),
            ),
          );
        },
      );
      final fmt = selectedPaper ?? PrintFormat.a4;
      // اگر فایل ورد غایب است، بازتولید — چاپ داخلی جایگزین نیست (بند د)
      final path = await DocxTemplateService.docxPath(formKey, fmt);
      if (!File(path).existsSync()) {
        await DocxTemplateService.exportAll();
      }
      final bytes = await File(await DocxTemplateService.docxPath(formKey, fmt))
          .readAsBytes();
      final sample = <String, String>{
        for (final k in PrintFormService.fieldCatalog[formKey]!.keys)
          k: 'نمونه ${k.replaceAll('{', '').replaceAll('}', '')}',
        '{accessories_all}': 'درب پشت|باتری|مموری|سیم کارت',
        '{accessories}': 'درب پشت|سیم کارت',
      };
      final items = <List<String>>[
        ['تغییر تاچ ال سی دی آیفون ۱۲', '1', '2500000', '2500000', 'قطعه'],
        ['خدمات نرم‌افزاری', '1', '500000', '500000', 'خدمات'],
      ];
      final pdf = await DocxTemplateService.renderDocxBytes(
        docxBytes: bytes,
        format: fmt,
        data: sample,
        items: items,
        itemColumns: const ['شرح', 'تعداد', 'مبلغ واحد', 'جمع'],
      );
      if (dlgCtx != null && dlgCtx!.mounted) Navigator.of(dlgCtx!).pop();
      dlgCtx = null;
      if (!mounted) return;
      // نوشتن در فایل موقت و سپس چاپ/ذخیره — ExportSaver مسیر می‌گیرد
      final tmpPath =
          '${Directory.systemTemp.path}/print-form-test-$formKey-${fmt.key}.pdf';
      File(tmpPath).writeAsBytesSync(pdf);
      await ExportSaver.printOrSave(
          context, tmpPath, 'print-form-test-$formKey-${fmt.key}.pdf');
      // R3-PRN-002 (4.0.1) — اگر چاپ به موتور داخلی افتاد، کاربر می‌داند
      if (DocPrintService.lastDocxFallbackNote != null &&
          mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(DocPrintService.lastDocxFallbackNote!),
            backgroundColor: Colors.orange));
      }
    } catch (e) {
      if (dlgCtx != null && dlgCtx!.mounted) Navigator.of(dlgCtx!).pop();
      dlgCtx = null;
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('خطا در چاپ آزمایشی: $e'),
          backgroundColor: Colors.red));
    }
  }

  @override
  Widget build(BuildContext context) {
    final cfg = AppThemeScope.of(context);
    final p = cfg.palette;
    if (loading) {
      return const Center(child: CircularProgressIndicator());
    }
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // v3.8.1 (فاز ۸) — Wrap به‌جای Row: با کنترل‌های فاز ۶ روی پنجره
        // باریک، دکمه‌ها از صفحه بیرون می‌زدند و چاپ در دسترس نبود
        Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 6,
            children: [
              const Icon(Icons.design_services, size: 20),
              const SizedBox(width: 8),
              AppText('تنظیمات فرم‌ها و چاپ',
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: p.textPrimary)),
              const SizedBox(width: 16),
              // انتخاب فرم
              DropdownButton<String>(
                value: formKey,
                items: [
                  for (final e in PrintFormService.forms.entries)
                    DropdownMenuItem(value: e.key, child: Text(e.value)),
                ],
                onChanged: (v) {
                  if (v == null || v == formKey) return;
                  formKey = v;
                  _load();
                },
                underline: const SizedBox(),
              ),
              const SizedBox(width: 10),
              // v3.8 (فاز ۶) — انتخاب کاغذ برای بوم/چاپ آزمایشی از ورد
              DropdownButton<PrintFormat>(
                value: selectedPaper ?? PrintFormat.a4,
                items: [
                  for (final f in PrintFormat.values)
                    DropdownMenuItem(value: f, child: Text(f.label)),
                ],
                onChanged: (v) {
                  if (v == null) return;
                  selectedPaper = v;
                  _load();
                },
                underline: const SizedBox(),
              ),
              const SizedBox(width: 10),
              // v3.8 (فاز ۶) — بند د: بازخوانی آنی بوم از آخرین فایل ورد
              OutlinedButton.icon(
                onPressed: _reloadFromWord,
                icon: const Icon(Icons.sync, size: 16),
                label: const Text('بازخوانی از ورد'),
              ),
              const SizedBox(width: 10),
              // فاز ۱۱ — کلید سربرگ برای همه قالب‌ها (لوگو/نام/آدرس/تلفن)
              FutureBuilder<bool>(
                future: ShopSettingsService.letterheadEnabled(),
                initialData: true,
                builder: (ctx, snap) =>
                    Row(mainAxisSize: MainAxisSize.min, children: [
                  Switch(
                    value: snap.data ?? true,
                    onChanged: (v) async {
                      await ShopSettingsService.setLetterhead(v);
                      setState(() {});
                    },
                  ),
                  const SizedBox(width: 2),
                  AppText('سربرگ روی همه فرم‌ها',
                      style: TextStyle(fontSize: 11.5, color: p.textSecondary)),
                ]),
              ),
              const SizedBox(width: 12),
              if (t == null)
                TextButton.icon(
                  onPressed: () {
                    setState(() {
                      t = PrintFormTemplate(formKey: formKey);
                    });
                  },
                  icon: const Icon(Icons.add, size: 17),
                  label: const Text('ساخت قالب جدید'),
                ),
              const SizedBox(width: 12),
              // v3.6.5 (آیتم ۶) — مدیریت فایل‌های ورد قالب‌ها
              TextButton.icon(
                onPressed: _openDocxManager,
                icon: const Icon(Icons.description_outlined, size: 17),
                label: const Text('قالب‌های ورد'),
              ),
              if (t != null) ...[
                TextButton.icon(
                  onPressed: _testPrint,
                  icon: const Icon(Icons.picture_as_pdf, size: 17),
                  label: const Text('چاپ آزمایشی'),
                ),
                // v0.14.3 — بازگشت به قالب پیش‌فرض ورد فقط وقتی قالب شخصی ذخیره شده
                if (isCustom)
                  TextButton.icon(
                    onPressed: _resetToDefault,
                    icon: const Icon(Icons.settings_backup_restore, size: 17),
                    label: const Text('بازگشت به پیش‌فرض'),
                  ),
                FilledButton.icon(
                  onPressed: _save,
                  icon: const Icon(Icons.save, size: 17),
                  label: const Text('ذخیره قالب'),
                ),
              ],
            ]),
        const SizedBox(height: 6),
        // v0.14.3 — نشان وضعیت قالب: پیش‌فرض ورد یا شخصی‌سازی‌شده
        if (t != null)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: (isCustom ? Colors.indigo : Colors.green)
                  .withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                  color: (isCustom ? Colors.indigo : Colors.green)
                      .withValues(alpha: 0.35)),
            ),
            child: AppText(
              isCustom
                  ? 'قالب شخصی‌سازی‌شده فعال است — با «بازگشت به پیش‌فرض» به فرم اصلی برنامه برمی‌گردید'
                  : 'قالب پیش‌فرض برنامه (مطابق فایل ورد) فعال است — هر تغییری بدهید و «ذخیره قالب» بزنید، همان برای چاپ استفاده می‌شود',
              style: TextStyle(
                  fontSize: 11.5,
                  color: isCustom ? Colors.indigo : Colors.green),
            ),
          ),
        if (t == null)
          Expanded(
            child: Center(
              child: AppText(
                  'برای این فرم هنوز قالبی ساخته نشده — با «ساخت قالب جدید» شروع کنید',
                  style: TextStyle(fontSize: 13, color: p.textSecondary)),
            ),
          )
        else ...[
          TabBar(
            controller: _tabCtl,
            tabs: const [
              Tab(text: '۱ — سربرگ و متن‌ها'),
              Tab(text: '۲ — بوم جانمایی'),
              Tab(text: '۳ — اقلام جدول‌ها'),
            ],
            labelColor: p.textPrimary,
          ),
          Expanded(
            child: TabBarView(
              controller: _tabCtl,
              children: [
                _textsTab(cfg),
                _canvasTab(cfg),
                _tablesTab(cfg),
              ],
            ),
          ),
        ],
      ]),
    );
  }

  // ═══ v3.6.5 (آیتم ۶) — مدیر فایل‌های ورد قالب‌ها ═══
  Future<void> _openDocxManager() async {
    final status = await DocxTemplateService.statusList();
    if (!mounted) return;
    final root = await DocxTemplateService.templatesRoot();
    await showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (ctx2, setD) => AlertDialog(
            icon: const Icon(Icons.description_outlined),
            title: const Text('قالب‌های ورد قالب‌های چاپ'),
            content: SizedBox(
              width: 560,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.indigo.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                          color: Colors.indigo.withValues(alpha: 0.3)),
                    ),
                    child: const Text(
                      'هر قالب در پوشه هم‌نام خودش با فایل ورد هر کاغذ است:\n'
                      'A4 = کاغذ A4  |  A5 = کاغذ A5  |  58 و 80 = پرینتر حرارتی ۵ و ۸ سانتی‌متر\n'
                      'فایل را در Word باز کنید، بازطراحی کنید و از داخل Word ذخیره کنید — '
                      'برنامه همان فایل را مبنای چاپ همان قالب/کاغذ قرار می‌دهد. '
                      'حذف فایل = بازگشت به قالب پیش‌فرض.',
                      style: TextStyle(fontSize: 12, height: 1.7),
                    ),
                  ),
                  const SizedBox(height: 6),
                  SelectableText('محل پوشه‌ها: $root',
                      style: const TextStyle(fontSize: 11.5)),
                  const SizedBox(height: 8),
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        for (final (formKey, folder, edited) in status)
                          ListTile(
                            dense: true,
                            leading: Icon(
                              edited.isEmpty
                                  ? Icons.check_circle_outline
                                  : Icons.edit_note,
                              size: 20,
                              color:
                                  edited.isEmpty ? Colors.green : Colors.indigo,
                            ),
                            title: Text(
                                DocxTemplateService.formTitleOf(formKey),
                                style: const TextStyle(fontSize: 13)),
                            subtitle: Text(
                              edited.isEmpty
                                  ? '$folder — همه کاغذها پیش‌فرض'
                                  : '$folder — ویرایش‌شده: ${edited.join('، ')}',
                              style: const TextStyle(fontSize: 11),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton.icon(
                onPressed: () async {
                  // باز کردن پوشه در File Explorer ویندوز / فایل‌منیجر اندروید ندارد
                  try {
                    if (Platform.isWindows) {
                      await Process.run('explorer.exe', [root]);
                    }
                  } catch (_) {}
                },
                icon: const Icon(Icons.folder_open, size: 17),
                label: const Text('باز کردن پوشه'),
              ),
              FilledButton.icon(
                onPressed: () async {
                  final n = await DocxTemplateService.exportAll(force: true);
                  setD(() {});
                  if (!ctx2.mounted) return;
                  ScaffoldMessenger.of(ctx2).showSnackBar(SnackBar(
                      content: Text(
                          '$n فایل ورد بازسازی شد (فایل‌های ویرایش‌شده شما جایگزین شدند)')));
                },
                icon: const Icon(Icons.build, size: 17),
                label: const Text('ساخت دوباره فایل‌های ورد'),
              ),
              TextButton(
                  onPressed: () => Navigator.pop(ctx2),
                  child: const Text('بستن')),
            ],
          ),
        ),
      ),
    );
  }

  // ═══ تب ۱ — سربرگ و متن‌ها ═══
  Widget _textsTab(ThemeConfig cfg) {
    final p = cfg.palette;
    final texts = t!.blocks.where((b) => b.type == 'text').toList();
    return ListView(
        padding: const EdgeInsets.symmetric(vertical: 10),
        children: [
          // v3.8.1 (فاز ۸) — Wrap: روی پنجره باریک از صفحه بیرون نمی‌زند
          Wrap(
              spacing: 10,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OutlinedButton.icon(
                  onPressed: () => _addBlock('text'),
                  icon: const Icon(Icons.post_add, size: 17),
                  label: const Text('متن جدید (تعهدات، سربرگ، یادداشت…)'),
                ),
                const SizedBox(width: 10),
                AppText(
                    'هر متن بعد از افزودن در تب «بوم جانمایی» با درگ به محل دلخواه منتقل می‌شود',
                    style: TextStyle(fontSize: 11.5, color: p.textSecondary)),
              ]),
          const SizedBox(height: 10),
          for (final b in texts)
            Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        TextButton.icon(
                          onPressed: () {
                            setState(() {
                              selectedId = b.id;
                              tab = 1;
                            });
                            _tabCtl.animateTo(1);
                          },
                          icon: const Icon(Icons.open_with, size: 16),
                          label: const Text('جانمایی در بوم'),
                        ),
                        const Spacer(),
                        IconButton(
                          tooltip: 'حذف',
                          icon: const Icon(Icons.delete_outline, size: 18),
                          onPressed: () {
                            setState(() {
                              t!.blocks.remove(b);
                              if (selectedId == b.id) selectedId = null;
                            });
                          },
                        ),
                      ]),
                      TextField(
                        controller: _ctrlFor('val:${b.id}', b.value),
                        maxLines: 6,
                        style: TextStyle(
                            fontSize: b.fontSize,
                            fontWeight:
                                b.bold ? FontWeight.bold : FontWeight.normal),
                        decoration: const InputDecoration(
                            labelText: 'متن — چند خطی (تایپ آزاد مانند ورد)'),
                        onChanged: (v) => b.value = v,
                      ),
                      const SizedBox(height: 8),
                      _propsRow(b, cfg),
                    ]),
              ),
            ),
          // فیلدهای برنامه — افزودن سریع به‌عنوان جزء
          Row(children: [
            OutlinedButton.icon(
              onPressed: () => _addBlock('field'),
              icon: const Icon(Icons.data_object, size: 17),
              label: const Text(
                  'افزودن فیلد برنامه (تاریخ، نام مشتری، شماره سند…)'),
            ),
          ]),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final e in PrintFormService.fieldCatalog[formKey]!.entries)
                InputChip(
                  label: Text('${e.value}  ${e.key}',
                      style: const TextStyle(fontSize: 10.5)),
                  onPressed: () {
                    final b = PrintBlock(
                      id: 'f${DateTime.now().millisecondsSinceEpoch}',
                      type: 'field',
                      value: e.key,
                      y: (10 + t!.blocks.length * 4) % 90,
                    );
                    setState(() {
                      t!.blocks.add(b);
                      selectedId = b.id;
                    });
                  },
                ),
            ],
          ),
        ]);
  }

  // ═══ تب ۲ — بوم جانمایی ═══
  Widget _canvasTab(ThemeConfig cfg) {
    final p = cfg.palette;
    final isA5 = t!.page == 'a5';
    const pageW = 360.0;
    final pageH = pageW * (isA5 ? 210 / 148 : 297 / 210);
    final sel = _sel;
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(
        child: ListView(padding: const EdgeInsets.all(10), children: [
          // v3.8.1 (فاز ۸) — Wrap: ردیف کاغذ/حاشیه روی پنجره باریک
          Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                AppText('اندازه کاغذ:',
                    style: TextStyle(fontSize: 12.5, color: p.textSecondary)),
                const SizedBox(width: 8),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'a4', label: Text('A4')),
                    ButtonSegment(value: 'a5', label: Text('A5')),
                  ],
                  selected: {t!.page},
                  onSelectionChanged: (v) {
                    setState(() => t!.page = v.first);
                  },
                ),
                const SizedBox(width: 16),
                AppText('حاشیه (میلی‌متر):',
                    style: TextStyle(fontSize: 12.5, color: p.textSecondary)),
                const SizedBox(width: 8),
                _marginField(0, 'بالا'),
                _marginField(1, 'پایین'),
                _marginField(2, 'چپ'),
                _marginField(3, 'راست'),
              ]),
          const SizedBox(height: 10),
          Wrap(spacing: 6, runSpacing: 6, children: [
            OutlinedButton.icon(
              onPressed: () => _addBlock('logo'),
              icon: const Icon(Icons.image, size: 17),
              label: const Text('لوگو'),
            ),
            const SizedBox(width: 6),
            OutlinedButton.icon(
              onPressed: () => _addBlock('stamp'),
              icon: const Icon(Icons.approval, size: 17),
              label: const Text('مهر'),
            ),
            const SizedBox(width: 6),
            OutlinedButton.icon(
              onPressed: () => _addBlock('sign_seller'),
              icon: const Icon(Icons.draw, size: 17),
              label: const Text('امضای فروشنده'),
            ),
            const SizedBox(width: 6),
            OutlinedButton.icon(
              onPressed: () => _addBlock('sign_customer'),
              icon: const Icon(Icons.pan_tool, size: 17),
              label: const Text('امضای مشتری'),
            ),
            const SizedBox(width: 6),
            OutlinedButton.icon(
              onPressed: () => _addBlock('qr'),
              icon: const Icon(Icons.qr_code, size: 17),
              label: const Text('QR'),
            ),
          ]),
          const SizedBox(height: 8),
          // v0.14.3 — اجزای جدید فرم‌های ورد — v3.8.1: Wrap (پنجره باریک)
          Wrap(spacing: 6, runSpacing: 6, children: [
            OutlinedButton.icon(
              onPressed: () => _addBlock('lfield'),
              icon: const Icon(Icons.label, size: 17),
              label: const Text('فیلد برچسب‌دار'),
            ),
            const SizedBox(width: 6),
            OutlinedButton.icon(
              onPressed: () => _addBlock('pattern'),
              icon: const Icon(Icons.pattern, size: 17),
              label: const Text('پترن قفل'),
            ),
            const SizedBox(width: 6),
            OutlinedButton.icon(
              onPressed: () => _addBlock('checklist'),
              icon: const Icon(Icons.checklist, size: 17),
              label: const Text('چک‌لیست لوازم'),
            ),
            const SizedBox(width: 6),
            OutlinedButton.icon(
              onPressed: () => _addBlock('workshop_table'),
              icon: const Icon(Icons.table_rows, size: 17),
              label: const Text('جدول عیوب و قطعات'),
            ),
            const SizedBox(width: 6),
            OutlinedButton.icon(
              onPressed: () => _addBlock('items_table'),
              icon: const Icon(Icons.table_rows, size: 17),
              label: const Text('جدول اقلام'),
            ),
            const SizedBox(width: 6),
            OutlinedButton.icon(
              onPressed: () => _addBlock('totals'),
              icon: const Icon(Icons.calculate, size: 17),
              label: const Text('جمع/تخفیف/خالص'),
            ),
          ]),
          const SizedBox(height: 14),
          Center(
            child: Container(
              width: pageW,
              height: pageH,
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border.all(color: Colors.grey.shade400),
                borderRadius: BorderRadius.circular(2),
              ),
              child: Stack(clipBehavior: Clip.none, children: [
                for (final b in t!.blocks)
                  Positioned(
                    left: b.x / 100 * pageW,
                    top: b.y / 100 * pageH,
                    child: GestureDetector(
                      onTap: () => setState(() => selectedId = b.id),
                      onPanUpdate: (d) {
                        setState(() {
                          b.x = (b.x + d.delta.dx / pageW * 100)
                              .clamp(0.0, 100.0);
                          b.y = (b.y + d.delta.dy / pageH * 100)
                              .clamp(0.0, 100.0);
                        });
                      },
                      child: Container(
                        width: b.w / 100 * pageW,
                        height: b.h / 100 * pageH,
                        decoration: BoxDecoration(
                          border: Border.all(
                              color: selectedId == b.id
                                  ? Colors.blue
                                  : Colors.grey.shade400,
                              width: selectedId == b.id ? 1.6 : 0.8),
                          color: selectedId == b.id
                              ? Colors.blue.withValues(alpha: 0.06)
                              : Colors.transparent,
                        ),
                        child: _blockPreview(b, cfg),
                      ),
                    ),
                  ),
              ]),
            ),
          ),
          const SizedBox(height: 8),
          AppText(
              'هر جزء را با کشیدن (درگ) روی بوم به محل دلخواه ببرید؛ برای جزئیات بیشتر آن را انتخاب کنید',
              style: TextStyle(fontSize: 11.5, color: p.textSecondary)),
        ]),
      ),
      // پنل مشخصات جزء انتخاب‌شده
      if (sel != null)
        SizedBox(
          width: 300,
          child: Card(
            margin: const EdgeInsets.all(10),
            child: ListView(
              padding: const EdgeInsets.all(12),
              children: [
                Row(children: [
                  Icon(_iconFor(sel.type), size: 17),
                  const SizedBox(width: 6),
                  Expanded(
                    child: AppText(
                        PrintFormService.blockTypeLabels[sel.type] ?? sel.type,
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 13)),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_outline, size: 18),
                    onPressed: _deleteSelected,
                  ),
                ]),
                const Divider(),
                if (sel.type == 'text' ||
                    sel.type == 'field' ||
                    sel.type == 'lfield') ...[
                  if (sel.type == 'field' || sel.type == 'lfield')
                    DropdownButtonFormField<String>(
                      initialValue: sel.value,
                      items: [
                        for (final e
                            in PrintFormService.fieldCatalog[formKey]!.entries)
                          DropdownMenuItem(
                              value: e.key,
                              child: Text('${e.value} ${e.key}',
                                  style: const TextStyle(fontSize: 12))),
                      ],
                      onChanged: (v) {
                        setState(() => sel.value = v ?? sel.value);
                      },
                      decoration:
                          InputDecoration(labelText: 'کدام فیلد چاپ شود'),
                    ),
                  // v0.14.3 — برچسب فیلد برچسب‌دار («برچسب: مقدار» مطابق فرم ورد)
                  if (sel.type == 'lfield')
                    TextField(
                      controller: _ctrlFor('lfield:${sel.id}', sel.label),
                      decoration: const InputDecoration(
                          labelText: 'برچسب (مانند: نام مشتری)'),
                      onChanged: (v) => sel.label = v,
                    ),
                  // متن تایپی — ویرایش آزاد؛ برای field/lfield مقدار از توکن بالا می‌آید
                  if (sel.type == 'text')
                    TextField(
                      controller: _ctrlFor('text:${sel.id}', sel.value),
                      maxLines: 5,
                      decoration: const InputDecoration(labelText: 'متن'),
                      onChanged: (v) => sel.value = v,
                    ),
                  const SizedBox(height: 8),
                ],
                if (sel.type == 'items_table') ...[
                  TextField(
                    controller: _ctrlFor('ttitle:${sel.id}', sel.tableTitle),
                    decoration: InputDecoration(
                        labelText: 'عنوان جدول (مانند: اقلام مصرفی)'),
                    onChanged: (v) => sel.tableTitle = v,
                  ),
                  const SizedBox(height: 8),
                ],
                if (sel.type == 'items_table') ...[
                  AppText('ستون‌های جدول:',
                      style: const TextStyle(fontSize: 12.5)),
                  const SizedBox(height: 4),
                  _columnToggle('desc', 'شرح'),
                  _columnToggle('qty', 'تعداد'),
                  _columnToggle('price', 'قیمت واحد'),
                  _columnToggle('total', 'جمع'),
                  _columnToggle('type', 'نوع قلم'),
                  const SizedBox(height: 8),
                ],
                _numField('num:${sel.id}:fs', 'اندازه فونت', sel.fontSize, (v) => sel.fontSize = v),
                CheckboxListTile(
                  dense: true,
                  title: const Text('بولد (درشت)'),
                  value: sel.bold,
                  onChanged: (v) => setState(() => sel.bold = v ?? false),
                ),
                _alignPicker(sel),
                const SizedBox(height: 4),
                _numField('num:${sel.id}:x', 'X — از چپ (%)', sel.x, (v) => sel.x = v),
                _numField('num:${sel.id}:y', 'Y — از بالا (%)', sel.y, (v) => sel.y = v),
                _numField('num:${sel.id}:w', 'عرض (%)', sel.w, (v) => sel.w = v),
                _numField('num:${sel.id}:h', 'ارتفاع (%)', sel.h, (v) => sel.h = v),
              ],
            ),
          ),
        ),
    ]);
  }

  // ═══ تب ۳ — اقلام جدول‌ها ═══
  Widget _tablesTab(ThemeConfig cfg) {
    final p = cfg.palette;
    final tables = t!.blocks.where((b) => b.type == 'items_table').toList();
    return ListView(padding: const EdgeInsets.all(10), children: [
      AppText(
          'در این بخش مشخص می‌کنید چه لیستی (اقلام مصرفی فاکتور، لوازم پذیرش) کجای صفحه چاپ شود و چه ستون‌هایی داشته باشد.',
          style:
              TextStyle(fontSize: 12.5, color: p.textSecondary, height: 1.7)),
      const SizedBox(height: 10),
      OutlinedButton.icon(
        onPressed: () => _addBlock('items_table'),
        icon: const Icon(Icons.table_rows, size: 17),
        label: const Text('افزودن جدول اقلام جدید'),
      ),
      const SizedBox(height: 10),
      for (final b in tables)
        Card(
          margin: const EdgeInsets.only(bottom: 10),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              TextField(
                controller: _ctrlFor('ttitle:${b.id}', b.tableTitle),
                decoration: const InputDecoration(
                    labelText: 'عنوان لیست — مانند «اقلام مصرفی فاکتور»'),
                onChanged: (v) => b.tableTitle = v,
              ),
              const SizedBox(height: 8),
              Wrap(children: [
                _columnToggle('desc', 'شرح'),
                _columnToggle('qty', 'تعداد'),
                _columnToggle('price', 'قیمت واحد'),
                _columnToggle('total', 'جمع'),
                _columnToggle('type', 'نوع قلم'),
              ]),
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: () => setState(() => selectedId = b.id),
                icon: const Icon(Icons.open_with, size: 16),
                label: const Text('انتخاب در بوم برای جانمایی'),
              ),
            ]),
          ),
        ),
      AppText(
          'نکته: جدول اقلام فاکتور از «اقلام ثبت‌شده سفارش» و جدول پذیرش از «لوازم همراه» پر می‌شود.',
          style: TextStyle(fontSize: 11.5, color: p.textSecondary)),
    ]);
  }

  // ── ابزارهای کوچک ──
  Widget _columnToggle(String key, String label) {
    final sel = _sel;
    final cols = sel?.columns.split(',') ?? const [];
    final on = cols.contains(key);
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: FilterChip(
        label: Text(label, style: const TextStyle(fontSize: 11.5)),
        selected: on,
        onSelected: (v) {
          setState(() {
            final set = <String>{
              ...sel!.columns.split(',').where((e) => e.isNotEmpty)
            };
            v ? set.add(key) : set.remove(key);
            // ترتیب ثابت
            const order = ['desc', 'qty', 'price', 'total', 'type'];
            sel.columns = order.where(set.contains).join(',');
          });
        },
      ),
    );
  }

  Widget _propsRow(PrintBlock b, ThemeConfig cfg) => Wrap(
        spacing: 12,
        runSpacing: 4,
        children: [
          _numField('num:${b.id}:fs', 'اندازه فونت', b.fontSize, (v) => b.fontSize = v,
              width: 110),
          CheckboxListTile(
            dense: true,
            title: const Text('بولد'),
            value: b.bold,
            onChanged: (v) => setState(() => b.bold = v ?? false),
          ),
          _alignPickerInline(b),
        ],
      );

  Widget _alignPicker(PrintBlock b) => _alignPickerInline(b);

  Widget _alignPickerInline(PrintBlock b) => Row(children: [
        const Text('چینش: ', style: TextStyle(fontSize: 12.5)),
        for (final e in const [
          MapEntry('right', 'راست'),
          MapEntry('center', 'وسط'),
          MapEntry('left', 'چپ'),
        ])
          Padding(
            padding: const EdgeInsets.only(left: 6),
            child: ChoiceChip(
              label: Text(e.value, style: const TextStyle(fontSize: 11.5)),
              selected: b.align == e.key,
              onSelected: (_) => setState(() => b.align = e.key),
            ),
          ),
      ]);

  /// R6-UI-006/PERF-005 (4.0.2) — cache controllerها؛ دیگر controller
  /// تازه در هر build ساخته نمی‌شود (نشتی + پرش مکان‌نما ممنوع)
  final Map<String, TextEditingController> _fieldCtrls = {};
  TextEditingController _ctrlFor(String key, String text) {
    final c =
        _fieldCtrls.putIfAbsent(key, () => TextEditingController(text: text));
    if (c.text != text) {
      c.value = TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length));
    }
    return c;
  }

  Widget _numField(String ctrlKey, String label, double value,
      void Function(double) onSet,
      {double width = 130}) {
    final ctrl = _ctrlFor(ctrlKey, value.toStringAsFixed(1));
    return SizedBox(
      width: width,
      child: TextField(
        controller: ctrl,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(labelText: label, isDense: true),
        onChanged: (v) {
          final d = double.tryParse(v.replaceAll('٫', '.'));
          if (d != null) onSet(d);
        },
      ),
    );
  }

  Widget _marginField(int i, String label) => SizedBox(
        width: 64,
        child: TextField(
          controller: _ctrlFor('margin:$i', t!.margins[i].toStringAsFixed(0)),
          keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: label, isDense: true),
          onChanged: (v) {
            final d = double.tryParse(v) ?? t!.margins[i];
            if (d >= 0 && d <= 60) t!.margins[i] = d;
          },
        ),
      );

  IconData _iconFor(String type) => switch (type) {
        'logo' => Icons.image,
        'stamp' => Icons.approval,
        'sign_seller' || 'sign_customer' => Icons.draw,
        'qr' => Icons.qr_code,
        'items_table' => Icons.table_rows,
        'workshop_table' => Icons.table_rows,
        'lfield' => Icons.label,
        'pattern' => Icons.pattern,
        'lh_top' || 'lh_bottom' => Icons.dashboard_outlined,
        'checklist' => Icons.checklist,
        'totals' => Icons.calculate,
        'field' => Icons.data_object,
        _ => Icons.text_fields,
      };

  // پیش‌نمایش جزء روی بوم
  Widget _blockPreview(PrintBlock b, ThemeConfig cfg) {
    final p = cfg.palette;
    final style = TextStyle(
        fontSize: (b.fontSize * 0.72).clamp(6, 22),
        fontWeight: b.bold ? FontWeight.bold : FontWeight.normal,
        color: Colors.black87);
    final align = switch (b.align) {
      'center' => TextAlign.center,
      'left' => TextAlign.left,
      _ => TextAlign.right,
    };
    switch (b.type) {
      case 'logo':
      case 'stamp':
      case 'sign_seller':
        return const Icon(Icons.image_outlined, size: 26, color: Colors.grey);
      case 'sign_customer':
        return Container(
          alignment: Alignment.bottomCenter,
          padding: const EdgeInsets.only(bottom: 2),
          child: Text('امضای مشتری',
              style: TextStyle(fontSize: 9, color: Colors.grey.shade600)),
        );
      case 'qr':
        return const Icon(Icons.qr_code_2, size: 28, color: Colors.grey);
      case 'lh_top':
      case 'lh_bottom':
        // نسخه ۳ — فاز ۲ (بند ۴): پیش‌نمایش سربرگ سه‌خانه‌ای فرم‌های کاغذی
        return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (b.type == 'lh_top')
                Center(
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 1),
                    decoration: BoxDecoration(
                        border: Border.all(color: Colors.grey.shade500)),
                    child: Text('بنام خدا',
                        style: TextStyle(
                            fontSize: 8.5,
                            fontWeight: FontWeight.bold,
                            color: Colors.black87)),
                  ),
                ),
              const SizedBox(height: 3),
              Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (final t in (b.type == 'lh_top'
                    ? [
                        'محل درج لوگو شرکت',
                        'محل درج نام شرکت',
                        'محل تاریخ و شماره فاکتور'
                      ]
                    : [
                        'محل درج مهر شرکت',
                        'آدرس و شماره تلفن',
                        'محل درج QR code'
                      ]))
                  Expanded(
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 1.5),
                      decoration: BoxDecoration(
                          border: Border.all(color: Colors.grey.shade500)),
                      alignment: Alignment.center,
                      padding: const EdgeInsets.all(2),
                      child: Text(t,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontSize: 8, color: Colors.grey.shade700)),
                    ),
                  ),
              ]),
            ]);
      case 'items_table':
        return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (b.tableTitle.isNotEmpty)
                Text(b.tableTitle, style: style, textAlign: align),
              Container(
                height: b.h / 100 * 566,
                decoration: BoxDecoration(
                    border: Border.all(color: Colors.grey.shade300)),
                child: Row(children: [
                  for (final c in b.columns.split(','))
                    Expanded(
                      flex: c.trim() == 'desc' ? 3 : 1,
                      child: Container(
                        decoration: BoxDecoration(
                            border: Border.all(
                                color: Colors.grey.shade300, width: 0.5)),
                        alignment: Alignment.center,
                        child: Text(
                            switch (c.trim()) {
                              'desc' => 'شرح',
                              'qty' => 'تعداد',
                              'price' => 'قیمت',
                              'total' => 'جمع',
                              'type' => 'نوع',
                              _ => c,
                            },
                            style: const TextStyle(fontSize: 8.5)),
                      ),
                    ),
                ]),
              ),
            ]);
      case 'totals':
        return Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Text('جمع کل — مبلغ', style: style, textAlign: align),
          Text('تخفیف — مبلغ', style: style, textAlign: align),
          Text('مبلغ نهایی — مبلغ', style: style, textAlign: align),
        ]);
      case 'field':
        return Text(
            '${PrintFormService.fieldCatalog[formKey]?[b.value] ?? b.value}: مقدار',
            style: style,
            textAlign: align,
            overflow: TextOverflow.ellipsis);
      case 'lfield':
        return Text(
            '${b.label.isEmpty ? 'برچسب' : b.label}: ${PrintFormService.fieldCatalog[formKey]?[b.value] ?? 'مقدار'}',
            style: style,
            textAlign: align,
            overflow: TextOverflow.ellipsis);
      case 'pattern':
        return Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          SizedBox(
            width: 44,
            child: Table(
              border: TableBorder.all(color: Colors.grey.shade400, width: 0.6),
              children: [
                for (var r = 0; r < 3; r++)
                  TableRow(children: [
                    for (var c = 0; c < 3; c++)
                      Padding(
                        padding: const EdgeInsets.all(2),
                        child: Text('•',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                fontSize: 9, color: Colors.grey.shade600)),
                      ),
                  ]),
              ],
            ),
          ),
          const SizedBox(height: 3),
          Text('پترن قفل: ۱ - ۵ - ۹',
              style: TextStyle(fontSize: 8, color: Colors.grey.shade600)),
        ]);
      case 'checklist':
        return Wrap(
          spacing: 10,
          runSpacing: 3,
          alignment: WrapAlignment.end,
          children: [
            for (final a in const ['درب پشت', 'باتری', 'مموری', 'سیم کارت'])
              Row(mainAxisSize: MainAxisSize.min, children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                      border:
                          Border.all(color: Colors.grey.shade600, width: 0.8)),
                ),
                const SizedBox(width: 3),
                Text(a, style: const TextStyle(fontSize: 8.5)),
              ]),
          ],
        );
      case 'workshop_table':
        return Table(
          border: TableBorder.all(color: Colors.grey.shade400, width: 0.5),
          columnWidths: const {
            0: FlexColumnWidth(1),
            1: FlexColumnWidth(4.2),
            2: FlexColumnWidth(1.8),
          },
          children: [
            TableRow(
              decoration: BoxDecoration(color: Colors.grey.shade200),
              children: const [
                Padding(
                    padding: EdgeInsets.all(2),
                    child: Text('ردیف',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 8))),
                Padding(
                    padding: EdgeInsets.all(2),
                    child: Text('عیوب و قطعات تعویض شده',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 8))),
                Padding(
                    padding: EdgeInsets.all(2),
                    child: Text('مبلغ (تومان)',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 8))),
              ],
            ),
            for (var i = 0; i < 3; i++)
              TableRow(children: [
                Padding(
                    padding: const EdgeInsets.all(2),
                    child: Text('${i + 1}',
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 7.5))),
                const Padding(
                    padding: EdgeInsets.all(2),
                    child: Text('', style: TextStyle(fontSize: 7.5))),
                const Padding(
                    padding: EdgeInsets.all(2),
                    child: Text('', style: TextStyle(fontSize: 7.5))),
              ]),
            TableRow(children: [
              const Padding(
                  padding: EdgeInsets.all(2),
                  child: Text('', style: TextStyle(fontSize: 7.5))),
              const Padding(
                  padding: EdgeInsets.all(2),
                  child: Text('جمع به حروف : … تومان',
                      textAlign: TextAlign.right,
                      style: TextStyle(fontSize: 7.5))),
              const Padding(
                  padding: EdgeInsets.all(2),
                  child: Text('۱٬۲۳۴٬۵۶۷',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 7.5))),
            ]),
          ],
        );
      default:
        return Text(b.value.isEmpty ? 'متن تایپی…' : b.value,
            style: style, textAlign: align);
    }
  }
}
