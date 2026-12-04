import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:taexpense/app_constants.dart';
import 'package:taexpense/models/prompt_result.dart';
import 'package:taexpense/services/prompt_service.dart';
import 'package:taexpense/services/master_data_store.dart';
import 'package:taexpense/services/transaction_service.dart' as TransactionService;
import 'package:taexpense/session.dart';
import 'package:taexpense/utils/utils.dart';
import '../models/user_model.dart';
import '../theme/app_theme.dart';
import 'create_transaction_screen.dart';
import '../l10n/app_localizations.dart';

// ── Message model ─────────────────────────────────────────────────────────────
class _Msg {
  final String text;
  final bool isUser;
  final PromptResult? result;
  final bool isLoading;
  bool isSaving;
  bool isSaved;
  _Msg({
    required this.text,
    required this.isUser,
    this.result,
    this.isLoading = false,
    this.isSaving = false,
    this.isSaved = false,
  });
}

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});
  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> with TickerProviderStateMixin {
  final _textCtrl = TextEditingController();
  final _scroll = ScrollController();
  final _stt = SpeechToText();
  final List<_Msg> _msgs = [];
  // Sử dụng getter để truy cập localization thông qua context của State
  AppLocalizations get t => AppLocalizations.of(context)!;

  bool _sttReady = false, _listening = false;
  late AnimationController _micAnim;

  @override
  void initState() {
    super.initState();
    _micAnim = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 800))
      ..repeat(reverse: true);
    _initStt();
  }

  @override
  void dispose() {
    _textCtrl.dispose();
    _scroll.dispose();
    _micAnim.dispose();
    super.dispose();
  }

  Future<void> _initStt() async {
    _sttReady = await _stt.initialize(
        onError: (_) => setState(() => _listening = false));

    t.chatbotWelcomeMessage; // Truy cập để đảm bảo localization đã sẵn sàng
    _addBot(t.chatbotWelcomeMessage);

    setState(() {});
  }

  void _addBot(String text, {PromptResult? result}) {
    setState(() => _msgs.add(_Msg(text: text, isUser: false, result: result)));
    _scrollDown();
  }

  void _addUser(String text) {
    setState(() => _msgs.add(_Msg(text: text, isUser: true)));
    _scrollDown();
  }

  void _addLoading() {
    setState(() => _msgs.add(_Msg(text: '', isUser: false, isLoading: true)));
    _scrollDown();
  }

  void _removeLoading() {
    setState(() {
      _msgs.removeWhere((m) => m.isLoading);
    });
  }

  void _scrollDown() {
    Future.delayed(const Duration(milliseconds: 100), () {
      if (_scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
      }
    });
  }

  Future<void> _send(String text) async {
    final t = text.trim();
    if (t.isEmpty) return;
    _textCtrl.clear();
    _addUser(t);
    _addLoading();

    // final auth = context.read<AuthProvider>();
    final token = Session.token!;
    final userId = Session.user!.id;

    try {
      final result = await sendPrompt(t, userId!, token);
      _removeLoading();

      if (result == null) {
        _addBot('❌ Cannot parse the transaction. Please try again.');
        return;
      } else {
        // Nếu có dữ liệu transaction, hiển thị thông tin chi tiết
        final botText = formatTransactionText(result.data);
        _addBot(botText, result: result);
      }
    } on ApiException catch (e) {
      _removeLoading();
      _addBot('❌ Error: ${e.message}');
    } catch (_) {
      _removeLoading();
      _addBot('❌ Cannot connect to server. Please try again.');
    }
  }

  Future<void> _saveNow(_Msg msg) async {
    if (msg.result == null || msg.isSaved || msg.isSaving) return;

    setState(() => msg.isSaving = true);

    try {
      final d = msg.result!.data;
      final wallets = MasterDataStore().wallets;
      final categories = MasterDataStore().categories;

      final fromWallet = d.wallet != null
          ? wallets.where((w) => w.id == d.wallet!.id).firstOrNull ??
              (wallets.isNotEmpty ? wallets.first : null)
          : (wallets.isNotEmpty ? wallets.first : null);

      final toWallet = d.toWallet != null
          ? wallets.where((w) => w.id == d.toWallet!.id).firstOrNull ??
              (wallets.length > 1 ? wallets[1] : null)
          : (wallets.length > 1 ? wallets[1] : null);

      final matchedCategory =
          categories.where((c) => c.id == d.category).firstOrNull;

      final payload = {
        'type': d.type,
        'wallet_id': fromWallet?.id ?? 1,
        'to_wallet_id': d.type == AppConstants.TRANSFER ? toWallet?.id : null,
        'amount': d.amount,
        'receive_amount': d.receiveAmount,
        'currency': fromWallet?.currency ?? d.currency,
        'category_id': d.type == AppConstants.TRANSFER
            ? null
            : (matchedCategory?.id ?? d.category),
        'content': d.content,
        'note': d.note,
        'date_time': d.dateTime,
        'request_id': msg.result!.requestId,
      };

      await TransactionService.saveTransaction(payload, Session.token!);

      setState(() {
        msg.isSaving = false;
        msg.isSaved = true;
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Đã lưu giao dịch thành công',
              style: GoogleFonts.dmSans(fontWeight: FontWeight.w600)),
          backgroundColor: kPrimary,
          behavior: SnackBarBehavior.floating,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ));
        _addBot('✅ Giao dịch đã được lưu thành công.');
      }
    } on TransactionService.ApiException catch (e) {
      setState(() => msg.isSaving = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Lỗi: ${e.message}',
              style: GoogleFonts.dmSans(fontWeight: FontWeight.w600)),
          backgroundColor: kError,
          behavior: SnackBarBehavior.floating,
        ));
      }
    } catch (_) {
      setState(() => msg.isSaving = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Không thể kết nối đến máy chủ',
              style: GoogleFonts.dmSans(fontWeight: FontWeight.w600)),
          backgroundColor: kError,
          behavior: SnackBarBehavior.floating,
        ));
      }
    }
  }

  String formatTransactionText(dynamic d) {
    // 2. Xác định symbol, nếu không có trong map thì dùng chính mã currency
    final symbol = kCurrencySymbols[d.currency] ?? d.currency;
    final categoryName = MasterDataStore()
            .categories
            .where((category) => category.id == d.category)
            .firstOrNull
            ?.name ??
        '-';

    // 3. Logic định dạng số tiền
    String amtFmt;
    if (d.currency == 'VND') {
      // VND: Định dạng phân cách hàng ngàn, không có số thập phân
      amtFmt = NumberFormat('#,##0', 'vi_VN').format(d.amount);
    } else {
      // Các loại khác: Định dạng phân cách hàng ngàn và luôn có 2 số thập phân
      // Sử dụng 'en_US' làm locale để đảm bảo dấu phân cách thập phân là dấu chấm
      amtFmt = NumberFormat('#,##0.00', 'en_US').format(d.amount);
    }

    // 4. Xây dựng nội dung text
    final typeIcon = d.type == AppConstants.TRANSFER
        ? '**${t.transfer}**'
        : d.type == AppConstants.EXPENSE
            ? '**${t.expense}**'
            : '**${t.income}**';

    // Hiển thị dạng: 8.00 S$ hoặc 200,000 ₫
    final botText = '$typeIcon\n'
        '${t.amount}: **$amtFmt $symbol**\n'
        '${t.category}: **$categoryName**\n'
        '${t.content}: ${d.content}\n'
        '${d.note != null && d.note!.isNotEmpty ? '${t.location}: **${d.note}**\n' : ''}';

    return botText;
  }

  String _formatDt(String iso) {
    try {
      final dt = DateTime.parse(iso).toLocal();
      return DateFormat('HH:mm, dd/MM/yyyy').format(dt);
    } catch (_) {
      return iso;
    }
  }

  Future<void> _toggleMic() async {
    if (!_sttReady) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Microphone not available on this device')));
      return;
    }
    if (_listening) {
      await _stt.stop();
      setState(() => _listening = false);
    } else {
      setState(() => _listening = true);
      await _stt.listen(
        onResult: (r) {
          _textCtrl.text = r.recognizedWords;
          if (r.finalResult) {
            setState(() => _listening = false);
            if (r.recognizedWords.trim().isNotEmpty) _send(r.recognizedWords);
          }
        },
        listenFor: const Duration(seconds: 30),
        pauseFor: const Duration(seconds: 3),
        localeId: 'vi_VN',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBg,
      appBar: AppBar(
        title: Row(children: [
          Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                  color: kPrimary, borderRadius: BorderRadius.circular(10)),
              child: const Icon(Icons.smart_toy_rounded,
                  color: Colors.white, size: 18)),
          const SizedBox(width: 10),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(t.chatbotName,
                style: GoogleFonts.spaceGrotesk(
                    fontSize: 15, fontWeight: FontWeight.w700, color: kText)),
            Text('AI powered',
                style: GoogleFonts.dmSans(fontSize: 11, color: kPrimary)),
          ]),
        ]),
        backgroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded,
              size: 20, color: kText),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SafeArea(
        child: Column(children: [
          Expanded(
            child: ListView.builder(
              controller: _scroll,
              padding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              itemCount: _msgs.length,
              itemBuilder: (_, i) => _BubbleWidget(
                  msg: _msgs[i],
                  onReview: (r) {
                    Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) =>
                                CreateTransactionScreen(prefill: r.data)));
                  },
                  onSaveNow: (m) => _saveNow(m)),
            ),
          ),
          _InputBar(
            ctrl: _textCtrl,
            hint: t.chatInputHint,
            listeningText: t.listeningText,
            listening: _listening,
            micAnim: _micAnim,
            onSend: () => _send(_textCtrl.text),
            onMicTap: _toggleMic,
          ),
        ]),
      ),
    );
  }
}

// ── Chat bubble ───────────────────────────────────────────────────────────────
class _BubbleWidget extends StatelessWidget {
  final _Msg msg;
  final ValueChanged<PromptResult> onReview;
  final ValueChanged<_Msg> onSaveNow;
  const _BubbleWidget({
    required this.msg,
    required this.onReview,
    required this.onSaveNow,
  });

  @override
  Widget build(BuildContext context) {
    if (msg.isLoading) return _LoadingBubble();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        mainAxisAlignment:
            msg.isUser ? MainAxisAlignment.end : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (!msg.isUser) ...[
            Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                    color: kPrimary, borderRadius: BorderRadius.circular(10)),
                child: const Icon(Icons.smart_toy_rounded,
                    color: Colors.white, size: 16)),
            const SizedBox(width: 8),
          ],
          Flexible(
              child: Column(
            crossAxisAlignment:
                msg.isUser ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: msg.isUser ? kPrimary : Colors.white,
                  borderRadius: BorderRadius.only(
                    topLeft: const Radius.circular(16),
                    topRight: const Radius.circular(16),
                    bottomLeft: Radius.circular(msg.isUser ? 16 : 4),
                    bottomRight: Radius.circular(msg.isUser ? 4 : 16),
                  ),
                  boxShadow: [
                    BoxShadow(
                        color: Colors.black.withOpacity(0.06),
                        blurRadius: 8,
                        offset: const Offset(0, 2))
                  ],
                ),
                child: _BubbleText(text: msg.text, isUser: msg.isUser),
              ),
              if (msg.result != null) ...[
                const SizedBox(height: 8),
                if (msg.isSaved)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.check_circle_rounded,
                          color: kPrimary, size: 16),
                      const SizedBox(width: 6),
                      Text('Đã lưu giao dịch',
                          style: GoogleFonts.dmSans(
                              color: kPrimary,
                              fontWeight: FontWeight.w600,
                              fontSize: 13)),
                    ],
                  )
                else
                  _ActionButtons(
                    isSaving: msg.isSaving,
                    onSaveNow: () => onSaveNow(msg),
                    onReview: () => onReview(msg.result!),
                  ),
              ],
            ],
          )),
          if (msg.isUser) const SizedBox(width: 8),
        ],
      ),
    );
  }
}

class _ActionButtons extends StatelessWidget {
  final VoidCallback onSaveNow;
  final VoidCallback onReview;
  final bool isSaving;

  const _ActionButtons({
    required this.onSaveNow,
    required this.onReview,
    required this.isSaving,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Xem lại button (renamed from Xác nhận & Lưu)
        OutlinedButton.icon(
          onPressed: isSaving ? null : onReview,
          icon: const Icon(Icons.preview_rounded, size: 16, color: kPrimary),
          label: Text('Xem lại',
              style: GoogleFonts.dmSans(
                  color: kPrimary,
                  fontWeight: FontWeight.w700,
                  fontSize: 13.5)),
          style: OutlinedButton.styleFrom(
            side: const BorderSide(color: kPrimary, width: 1.5),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          ),
        ),
        const SizedBox(width: 8),
        // Lưu ngay button
        ElevatedButton.icon(
          onPressed: isSaving ? null : onSaveNow,
          icon: isSaving
              ? const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: Colors.white),
                )
              : const Icon(Icons.check_circle_outline_rounded,
                  size: 16, color: Colors.white),
          label: Text('Lưu ngay',
              style: GoogleFonts.dmSans(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                  fontSize: 13.5)),
          style: ElevatedButton.styleFrom(
            backgroundColor: kPrimary,
            elevation: 2,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          ),
        ),
      ],
    );
  }
}

class _BubbleText extends StatelessWidget {
  final String text;
  final bool isUser;
  const _BubbleText({required this.text, required this.isUser});

  @override
  Widget build(BuildContext context) {
    // Parse simple **bold** markdown
    final parts = text.split('**');
    final spans = <TextSpan>[];
    for (int i = 0; i < parts.length; i++) {
      spans.add(TextSpan(
        text: parts[i],
        style:
            TextStyle(fontWeight: i.isOdd ? FontWeight.w700 : FontWeight.w400),
      ));
    }
    return RichText(
        text: TextSpan(
      style: GoogleFonts.dmSans(
          fontSize: 14.5, color: isUser ? Colors.white : kText, height: 1.55),
      children: spans,
    ));
  }
}

class _LoadingBubble extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(children: [
          Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                  color: kPrimary, borderRadius: BorderRadius.circular(10)),
              child: const Icon(Icons.smart_toy_rounded,
                  color: Colors.white, size: 16)),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
                color: Colors.white, borderRadius: BorderRadius.circular(16)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              for (int i = 0; i < 3; i++) ...[
                _Dot(delay: i * 200),
                if (i < 2) const SizedBox(width: 4),
              ],
            ]),
          ),
        ]),
      );
}

class _Dot extends StatefulWidget {
  final int delay;
  const _Dot({required this.delay});
  @override
  State<_Dot> createState() => _DotState();
}

class _DotState extends State<_Dot> with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  late Animation<double> _anim;
  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 600))
      ..repeat(reverse: true);
    _anim = Tween(begin: 0.0, end: -6.0)
        .animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut));
    Future.delayed(Duration(milliseconds: widget.delay), () {
      if (mounted) _ctrl.repeat(reverse: true);
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _anim,
        builder: (_, __) => Transform.translate(
          offset: Offset(0, _anim.value),
          child: Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                  color: kPrimary.withOpacity(0.6), shape: BoxShape.circle)),
        ),
      );
}

// ── Input Bar ─────────────────────────────────────────────────────────────────
class _InputBar extends StatelessWidget {
  final TextEditingController ctrl;
  final bool listening;
  final String hint, listeningText;
  final AnimationController micAnim;
  final VoidCallback onSend;
  final VoidCallback onMicTap;
  const _InputBar(
      {required this.ctrl,
      required this.listening,
      required this.micAnim,
      required this.onSend,
      required this.onMicTap,
      required this.hint,
      required this.listeningText});

  @override
  Widget build(BuildContext context) => Container(
        color: Colors.white,
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        child: Column(children: [
          if (listening)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: AnimatedBuilder(
                animation: micAnim,
                builder: (_, __) => Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  decoration: BoxDecoration(
                      color: kError.withOpacity(0.08 + micAnim.value * 0.07),
                      borderRadius: BorderRadius.circular(20)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.mic, color: kError, size: 16),
                    const SizedBox(width: 6),
                    Text(listeningText,
                        style: GoogleFonts.dmSans(
                            color: kError,
                            fontWeight: FontWeight.w600,
                            fontSize: 13)),
                  ]),
                ),
              ),
            ),
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Expanded(
                child: TextField(
              controller: ctrl,
              minLines: 1,
              maxLines: 4,
              style: GoogleFonts.dmSans(fontSize: 15, color: kText),
              decoration: InputDecoration(
                hintText: hint,
                hintStyle: GoogleFonts.dmSans(color: kSubtext, fontSize: 15),
                filled: true,
                fillColor: kBg,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide: BorderSide.none),
                enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide: BorderSide.none),
                focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide: const BorderSide(color: kPrimary, width: 1.5)),
              ),
              onSubmitted: (_) => onSend(),
            )),
            const SizedBox(width: 8),
            // Mic button
            GestureDetector(
              onTap: onMicTap,
              child: AnimatedBuilder(
                animation: micAnim,
                builder: (_, __) {
                  final glow = listening ? micAnim.value : 0.0;
                  return Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: listening
                          ? Color.lerp(kError, const Color(0xFFFF6B6B), glow)!
                          : kPrimary,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(
                      listening ? Icons.mic_rounded : Icons.mic_none_rounded,
                      color: Colors.white,
                      size: 20,
                    ),
                  );
                },
              ),
            ),
            const SizedBox(width: 8),
            // Send button
            GestureDetector(
              onTap: onSend,
              child: Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                      color: kPrimary, borderRadius: BorderRadius.circular(14)),
                  child: const Icon(Icons.send_rounded,
                      color: Colors.white, size: 18)),
            ),
          ]),
        ]),
      );
}
