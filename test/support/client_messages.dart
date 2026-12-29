/// Replies and forwards in the markup mail clients write, with synthetic
/// names and addresses.
///
/// Each entry builds the message of one client from the text its sender
/// typed above the quoted or forwarded one, whose body is [clientOriginal].
library;

/// The body of every quoted and forwarded message.
const clientOriginal = 'The new budget is ready for review.';

typedef ClientMessage = String Function(String note);

const _ann = 'Ann Example &lt;ann@example.com&gt;';
const _bob = 'Bob Example &lt;bob@example.com&gt;';
const _attribution = 'On Mon, 3 Mar 2025 at 10:00, $_ann wrote:';

/// The header Outlook writes above a quoted and above a forwarded message
/// alike; its subject is the original message's.
const _outlookHeader =
    '<b>From:</b> $_ann<br><b>Sent:</b> Monday, March 3, 2025 10:00 AM<br>'
    '<b>To:</b> $_bob<br><b>Subject:</b> Budget';

const _outlookRule =
    '<hr style="display:inline-block;width:98%" tabindex="-1">';

String _outlookReplyForward(String header) =>
    '<div id="divRplyFwdMsg" dir="ltr"><font face="Calibri, sans-serif" '
    'style="font-size:11pt" color="#000000">$header</font><div>&nbsp;</div>'
    '</div>';

/// The clients that write the same markup above a quoted and above a
/// forwarded message, so that only the message's own subject or its note
/// tells the two apart.
final Map<String, ClientMessage> ambiguousClients = {
  'Outlook on the web': (note) =>
      '<div class="elementToProof" style="font-family:Aptos,Calibri,'
      'sans-serif;font-size:12pt">$note</div><div id="appendonsend"></div>'
      '$_outlookRule${_outlookReplyForward(_outlookHeader)}'
      '<div><div>$clientOriginal</div></div>',
  'Exchange, without #appendonsend': (note) =>
      '<div>$note</div>$_outlookRule${_outlookReplyForward(_outlookHeader)}'
      '<div>$clientOriginal</div>',
  'Outlook mobile': (note) =>
      '<div dir="ltr">$note</div>'
      '<div id="ms-outlook-mobile-signature" dir="ltr">Sent from my phone'
      '</div><div id="mail-editor-reference-message-container" '
      'class="ms-outlook-mobile-reference-message skipProofing">$_outlookRule'
      '${_outlookReplyForward(_outlookHeader)}<div>$clientOriginal</div>'
      '</div>',
  'Outlook for Mac': (note) =>
      '<div class="WordSection1"><p class="MsoNormal">$note</p>'
      '<div style="border:none;border-top:solid #B5C4DF 1.0pt;'
      'padding:3.0pt 0in 0in 0in"><p class="MsoNormal">$_outlookHeader</p>'
      '</div><p class="MsoNormal">$clientOriginal</p></div>',
  'Hotmail': (note) =>
      '<div dir="ltr">$note<br></div><hr id="stopSpelling">'
      '<div>$_outlookHeader<br><br>$clientOriginal</div>',
  'Outlook in plain-text style': (note) =>
      '<pre>$note\n\n-----Original Message-----\nFrom: $_ann\n'
      'Sent: Monday, March 3, 2025 10:00 AM\nTo: $_bob\nSubject: Budget\n\n'
      '$clientOriginal\n</pre>',
  'an underscore rule': (note) =>
      '<pre>$note\n\n________________________________\nFrom: $_ann\n'
      'Sent: Monday, March 3, 2025 10:00 AM\nTo: $_bob\nSubject: Budget\n\n'
      '$clientOriginal\n</pre>',
};

/// Forwards whose own markup says so.
final Map<String, ClientMessage> clientForwards = {
  'Gmail': (note) =>
      '<div dir="ltr">$note<br><br><div class="gmail_quote '
      'gmail_quote_container"><div dir="ltr" class="gmail_attr">---------- '
      'Forwarded message ---------<br>From: <strong class="gmail_sendername">'
      'Ann Example</strong> &lt;ann@example.com&gt;<br>Date: Mon, 3 Mar 2025 '
      'at 10:00<br>Subject: Budget<br>To: $_bob<br></div><br><br>'
      '<div dir="ltr">$clientOriginal</div></div></div>',
  'old Gmail': (note) =>
      '<div dir="ltr">$note<br><div class="gmail_quote">---------- Forwarded '
      'message ----------<br>From: <b class="gmail_sendername">Ann Example</b> '
      '<span dir="ltr">&lt;ann@example.com&gt;</span><br>Date: Mon, Mar 3, '
      '2014 at 10:00 AM<br>Subject: Budget<br>To: $_bob<br><br><br>'
      '<div dir="ltr">$clientOriginal</div></div></div>',
  'old Gmail in div.gmail_extra': (note) =>
      '<div dir="ltr">$note</div><div class="gmail_extra"><br>'
      '<div class="gmail_quote">---------- Forwarded message ----------<br>'
      'From: Ann Example<br>Date: Mon, Mar 3, 2014 at 10:00 AM<br>'
      'Subject: Budget<br>To: $_bob<br><br>$clientOriginal</div><br></div>',
  'Yahoo': (note) =>
      '<div class="ydp1a2b3cd4yahoo-style-wrap" style="font-size:13px;">'
      '<div dir="ltr" data-setdir="false">$note</div><div><br></div></div>'
      '<div id="ydp5e6f7a8byahoo_quoted_0123456789" '
      'class="ydp5e6f7a8byahoo_quoted"><div style="font-size:13px;">'
      '<div>----- Forwarded Message -----</div><div><b>From:</b> $_ann</div>'
      '<div><b>To:</b> $_bob</div><div><b>Sent:</b> Monday, March 3, 2025 at '
      '10:00:00 AM GMT+1</div><div><b>Subject:</b> Budget</div><div><br></div>'
      '<div><div id="yiv0123456789"><div>$clientOriginal</div></div></div>'
      '</div></div>',
  'Proton': (note) =>
      '<div style="font-family:Arial,sans-serif;font-size:14px;">$note</div>'
      '<div class="protonmail_quote">------- Forwarded Message -------<br>'
      'From: $_ann<br>Date: On Monday, March 3rd, 2025 at 10:00<br>'
      'Subject: Budget<br>To: $_bob<br><br><blockquote '
      'class="protonmail_quote" type="cite"><div>$clientOriginal</div>'
      '</blockquote><br></div>',
  'old Proton': (note) =>
      '<div>$note</div><div class="protonmail_quote">‐‐‐‐‐‐‐ Forwarded Message '
      '‐‐‐‐‐‐‐<br>From: $_ann<br>Subject: Budget<br><br><blockquote '
      'class="protonmail_quote" type="cite">$clientOriginal</blockquote></div>',
  'Thunderbird': (note) =>
      '<p>$note</p><div class="moz-forward-container"><br><br>-------- '
      'Forwarded Message --------<table class="moz-email-headers-table">'
      '<tbody><tr><th>Subject: </th><td>Budget</td></tr><tr><th>From: </th>'
      '<td>$_ann</td></tr></tbody></table><br><p>$clientOriginal</p></div>',
  'Yandex': (note) =>
      '<div>$note</div><div> </div><div>-------- Пересылаемое сообщение '
      '--------</div><div>03.03.2025, 10:00, "Ann Example" '
      '&lt;ann@example.com&gt;:</div><div> </div><div>$clientOriginal</div>'
      '<div>-------- Конец пересылаемого сообщения --------</div>',
  'iOS Mail': (note) =>
      '<div dir="ltr">$note</div><div dir="ltr"><br>Begin forwarded message:'
      '<br><br><blockquote type="cite"><b>From:</b> $_ann<br><b>Date:</b> 3 '
      'March 2025 at 10:00:00 CET<br><b>To:</b> $_bob<br><b>Subject:</b> '
      '<b>Budget</b><br><br></blockquote></div><blockquote type="cite">'
      '<div dir="ltr">﻿<div>$clientOriginal</div></div></blockquote>',
  'iOS Mail, header beside the text': (note) =>
      '<div dir="ltr">$note</div><div dir="ltr"><br>Begin forwarded message:'
      '<br><br></div><blockquote type="cite"><div dir="ltr"><b>From:</b> $_ann'
      '<br><b>Date:</b> 3 March 2025 at 10:00:00 CET<br><b>To:</b> $_bob<br>'
      '<b>Subject:</b> <b>Budget</b><br><br></div></blockquote>'
      '<blockquote type="cite"><div dir="ltr">﻿$clientOriginal</div>'
      '</blockquote>',
  for (final phrase in appleForwardPhrases)
    'Apple Mail, $phrase': (note) =>
        '<div>$note</div><div><br><blockquote type="cite"><div>$phrase</div>'
        '<br class="Apple-interchange-newline"><div style="margin:0"><b>From: '
        '</b>$_ann</div><div style="margin:0"><b>Subject: </b><b>Budget</b>'
        '</div><div style="margin:0"><b>Date: </b>3 March 2025</div>'
        '<div style="margin:0"><b>To: </b>$_bob</div><br>'
        '<div>$clientOriginal</div></blockquote></div>',
};

/// How Apple Mail introduces a forwarded message, by language.
const appleForwardPhrases = [
  'Begin forwarded message:',
  'Anfang der weitergeleiteten Nachricht:',
  'Début du message réexpédié :',
  'Début du message transféré :',
  'Inicio del mensaje reenviado:',
  'Inizio messaggio inoltrato:',
  'Início da mensagem reencaminhada:',
  'Início da mensagem encaminhada:',
  'Begin doorgestuurd bericht:',
  'Początek przekazywanej wiadomości:',
  'Начало переадресованного сообщения:',
  'Початок переадресованого повідомлення:',
  'Початок листа, що пересилається:',
  'İletilen ileti başlangıcı:',
  '転送されたメッセージ:',
  '下面是被转发的邮件：',
  '以下是被轉寄的郵件：',
];

/// Replies whose own markup says so.
final Map<String, ClientMessage> clientReplies = {
  'Gmail': (note) =>
      '<div dir="ltr"><div dir="ltr">$note</div><br><div class="gmail_quote '
      'gmail_quote_container"><div dir="ltr" class="gmail_attr">$_attribution'
      '<br></div><blockquote class="gmail_quote" style="margin:0px 0px 0px '
      '0.8ex;border-left:1px solid rgb(204,204,204);padding-left:1ex">'
      '<div dir="ltr">$clientOriginal</div>\n</blockquote></div></div>',
  'old Gmail': (note) =>
      '<div dir="ltr">$note</div><div class="gmail_extra"><br>'
      '<div class="gmail_quote">On Mon, Mar 3, 2014 at 10:00 AM, Ann Example '
      '<span dir="ltr">&lt;<a href="mailto:ann@example.com">ann@example.com'
      '</a>&gt;</span> wrote:<br><blockquote class="gmail_quote" '
      'style="margin:0 0 0 .8ex"><div>$clientOriginal</div></blockquote>'
      '</div><br></div>',
  'Yahoo': (note) =>
      '<div class="ydp1a2b3cd4yahoo-style-wrap"><div dir="ltr" '
      'data-setdir="false">$note</div><div><br></div></div>'
      '<div id="ydp5e6f7a8byahoo_quoted_0123456789" '
      'class="ydp5e6f7a8byahoo_quoted"><div><div>On Monday, March 3, 2025 at '
      '10:00:00 AM GMT+1, $_ann wrote:</div><div><br></div><div><br></div>'
      '<div><div id="yiv0123456789"><div>$clientOriginal</div>'
      '<blockquote type="cite">An older question?</blockquote>'
      '<div>Regards, Ann</div></div></div></div></div>',
  'Proton': (note) =>
      '<div>$note</div><div class="protonmail_quote">On Monday, March 3rd, '
      '2025 at 10:00, $_ann wrote:<br><br><blockquote '
      'class="protonmail_quote" type="cite">$clientOriginal</blockquote><br>'
      '</div>',
  'old Proton': (note) =>
      '<div>$note</div><div class="protonmail_quote">‐‐‐‐‐‐‐ Original Message '
      '‐‐‐‐‐‐‐<br>On Monday, March 3rd, 2025 at 10:00, $_ann wrote:<br><br>'
      '<blockquote class="protonmail_quote" type="cite">$clientOriginal'
      '</blockquote></div>',
  'Apple Mail': (note) =>
      '<div>$note</div><div><br><blockquote type="cite"><div>On 3 Mar 2025, '
      'at 10:00, $_ann wrote:</div><br class="Apple-interchange-newline">'
      '<div>$clientOriginal</div></blockquote></div>',
  'iOS Mail': (note) =>
      '<div dir="ltr">$note</div><div dir="ltr"><br><blockquote type="cite">'
      'On 3 Mar 2025, at 10:00, $_ann wrote:<br><br></blockquote></div>'
      '<blockquote type="cite"><div dir="ltr">﻿$clientOriginal</div>'
      '</blockquote>',
  'Thunderbird': (note) =>
      '<p>$note</p><div class="moz-cite-prefix">On 3/3/25 10:00, Ann Example '
      'wrote:<br></div><blockquote type="cite" '
      'cite="mid:1@example.com"><p>$clientOriginal</p></blockquote>',
  'Yandex': (note) =>
      '<div>$note</div><div> </div><div>03.03.2025, 10:00, "Ann Example" '
      '&lt;ann@example.com&gt;:</div><blockquote><p>$clientOriginal</p>'
      '</blockquote>',
  'Fastmail': (note) =>
      '<div>$note<br></div><div><br></div><div>On Mon, Mar 3, 2025, at 10:00 '
      'AM, Ann Example wrote:<br></div><blockquote type="cite" id="qt">'
      '<div>$clientOriginal<br></div></blockquote><div><br></div>',
};

/// Replies written between or below the quoted text, each with two
/// answers. None of the quoted text says "answer".
const Map<String, String> interleavedReplies = {
  'Gmail':
      '<div dir="ltr"><div>See inline.</div><br><div class="gmail_quote '
      'gmail_quote_container"><div dir="ltr" class="gmail_attr">$_attribution'
      '<br></div><blockquote class="gmail_quote" style="margin:0 0 0 .8ex">'
      '<div dir="ltr">When do we start?</div></blockquote><div><br></div>'
      '<div>First answer: on Monday.</div><div>&nbsp;</div><blockquote '
      'class="gmail_quote" style="margin:0 0 0 .8ex"><div>Who pays?</div>'
      '</blockquote><div><br></div><div>Second answer: we do.</div></div>'
      '</div>',
  'Gmail, answers only':
      '<div class="gmail_quote"><div class="gmail_attr">$_attribution</div>'
      '<blockquote class="gmail_quote">When do we start?</blockquote>'
      '<div>First answer: on Monday.</div><blockquote class="gmail_quote">'
      'Who pays?</blockquote><div>Second answer: we do.</div></div>',
  'Gmail, below the quoted text':
      '<div class="gmail_quote"><div class="gmail_attr">$_attribution</div>'
      '<blockquote class="gmail_quote"><div>When do we start?</div>'
      '<div>Who pays?</div></blockquote><div><br></div><div>First answer: on '
      'Monday.</div><div>Second answer: we do.</div></div>',
  'Gmail, before the first quoted block':
      '<div>See inline.</div><div class="gmail_quote"><div '
      'class="gmail_attr">$_attribution<br></div><div>First answer: on '
      'Monday.</div><blockquote class="gmail_quote">When do we start?<br>'
      'Who pays?</blockquote><div>Second answer: we do.</div></div>',
  'old Gmail':
      '<div>See inline.</div><div class="gmail_extra"><div '
      'class="gmail_quote">On Mon, Mar 3, 2014 at 10:00 AM, $_ann wrote:<br>'
      '<blockquote class="gmail_quote">When do we start?</blockquote>First '
      'answer: on Monday.<br><blockquote class="gmail_quote">Who pays?'
      '</blockquote>Second answer: we do.<br></div></div>',
  'Yahoo':
      '<div>See inline.</div><div class="yahoo_quoted" id="yahoo_quoted_1">'
      '<div><div>On Monday, March 3, 2025 at 10:00:00 AM, $_ann wrote:</div>'
      '<blockquote>When do we start?</blockquote><div>First answer: on '
      'Monday.</div><blockquote>Who pays?</blockquote><div>Second answer: we '
      'do.</div></div></div>',
  'Yahoo, below the quoted text':
      '<div class="yahoo_quoted" id="yahoo_quoted_1"><div><div>On Monday, '
      'March 3, 2025 at 10:00:00 AM, $_ann wrote:</div><div><br></div><div>'
      '<div id="yiv0123456789"><div>When do we start?</div><div>Who pays?'
      '</div></div></div><div>First answer: on Monday.</div><div>Second '
      'answer: we do.</div></div></div>',
  'Proton':
      '<div>See inline.</div><div class="protonmail_quote">On Monday, March '
      '3rd, 2025 at 10:00, $_ann wrote:<br><blockquote '
      'class="protonmail_quote" type="cite">When do we start?</blockquote>'
      '<div>First answer: on Monday.</div><blockquote '
      'class="protonmail_quote" type="cite">Who pays?</blockquote>'
      '<div>Second answer: we do.</div></div>',
};
