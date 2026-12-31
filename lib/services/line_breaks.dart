/// Where a long stretch of speech is broken into lines, by the rules of the
/// language spoken.
///
/// Someone who talks on without a pause gives one endless line. It is broken
/// where the language itself allows a breath: Vietnamese and European
/// languages open a new thought with a small word ("nhưng", "because"), so
/// the line ends before it; Japanese and Korean close one with an ending
/// ("ので", "는데"), so the line ends after it; Chinese has no spaces and
/// opens clauses with words such as 但是. A real pause of the speaker counts
/// in every language.
///
/// How long a line may grow: 22 to 25 words of Vietnamese, the user's own
/// choice, and for every other language as much as says the same. That was
/// measured on the same sentences in all languages (FLEURS, about 1,400 to
/// 1,960 a language, 27/12/2026); the first words of clauses come from the
/// words found around commas there.
library;

import 'vietnamese.dart';
import 'vietnamese_words.dart';

/// Breaking rules of one language.
class LineRule {
  const LineRule(
    this.from,
    this.to, {
    this.letters = false,
    this.opens = const {},
    this.leans = const {},
    this.closes = const [],
    this.rests = const {},
    this.holds = const {},
    this.clings = const {},
    this.whole = const {},
  });

  /// A line is best between these lengths, in words, or in characters when
  /// [letters] is set.
  final int from;
  final int to;

  /// Whether the language is written without spaces between words.
  final bool letters;

  /// Words that open a new clause: best broken before.
  final Set<String> opens;

  /// Words that open a smaller part, such as a preposition.
  final Set<String> leans;

  /// Endings that close a clause: best broken after.
  final List<String> closes;

  /// Words, or endings where [letters] is set, that close a smaller part.
  final Set<String> rests;

  /// Words that belong to the next one: never broken after.
  final Set<String> holds;

  /// Words that belong to the one before: never broken before.
  final Set<String> clings;

  /// Pairs of words that are one word or phrase.
  final Set<String> whole;
}

/// Rule for a language without its own: about the middle of the others.
const _plain = LineRule(16, 18);

const lineRules = <String, LineRule>{
  'vi': LineRule(
    22,
    25,
    opens: {
      'nhưng', 'vì', 'nên', 'mà', 'nếu', 'tuy', 'hoặc', 'và', 'rồi', //
      'còn',
      'khi',
      'mặc',
      'ngoài',
      'đồng',
      'tức',
      'bởi',
      'để',
      'nghĩa',
      'vậy',
      'thế',
    },
    leans: {
      'thì', 'cho', 'hay', 'do', 'sau', 'trước',
      'trong', 'trên', 'dưới', 'với', 'từ', 'về', 'bằng', 'ở', 'tại', //
      'theo', 'các', 'những', 'một', 'mỗi', 'chúng', 'mình', 'tôi', 'em',
      'anh', 'chị', 'họ', 'bạn', 'nó', 'đã', 'đang', 'sẽ', 'cũng', 'vẫn',
      'là', 'có', 'như', 'nơi',
    },
    rests: {
      'này', 'đó', 'kia', 'ấy', 'nhé', 'ạ', 'nhỉ', 'nữa', 'vậy', 'nhau', //
      'rồi', 'đây', 'hết', 'luôn', 'xong', 'à', 'nhá', 'ha', 'chứ',
    },
    holds: {
      'của', 'và', 'là', 'một', 'các', 'những', 'cái', 'chiếc', 'trong', //
      'trên', 'dưới', 'ở', 'với', 'cho', 'từ', 'đến', 'về', 'bằng', 'để',
      'đã', 'đang', 'sẽ', 'không', 'chưa', 'rất', 'được', 'bị', 'có', 'mỗi',
      'mọi', 'thì', 'mà', 'nhưng', 'nếu', 'khi', 'vì', 'do', 'tại', 'theo',
      'như',
      'hơn',
      'số',
      'cũng',
      'vẫn',
      'phải',
      'nên',
      'hoặc',
      'hay',
      'còn',
      'cùng',
      'việc',
      'sự',
      'thứ',
      'hãy',
      'đừng',
      'chỉ', 'vào', 'tuy', 'mặc', 'bởi', 'nơi',
    },
    whole: {
      'bàn là',
      'đồng nghĩa',
      'mặt trước',
      'tổng số',
      'bên trong',
      'bên trên',
      'bên dưới',
      'bên ngoài',
      'đối với', //
      'lý do', 'lí do', 'tự do', 'bởi vì', 'cho nên', 'mặc dù', 'cho dù',
      'trở về', 'trở nên', 'làm cho', 'sau khi', 'trước khi', 'trong khi',
      'mỗi khi', 'đôi khi', 'ngay khi', 'cho đến', 'cho tới', 'sau đó',
      'trước đó', 'trong đó', 'do đó', 'vì vậy', 'vì thế', 'như vậy',
      'như thế', 'thế nào', 'cùng với', 'so với', 'hiện tại', 'tồn tại',
      'chúng ta', 'chúng tôi', 'chúng em', 'chúng mình', 'bọn em',
      'bọn mình', 'bọn anh', 'các bạn', 'các anh', 'các em', 'các chị',
      'đồng thời', 'ngay sau', 'trở thành', 'dành cho', 'giúp cho',
      'gửi cho', 'đưa cho', 'gia đình', 'như là', 'tức là', 'nghĩa là',
      'gọi là', 'đó là', 'hay là', 'hoặc là', 'nếu mà', 'thế mà', 'vậy mà',
      'nhưng mà', 'rồi thì', 'có thể', 'kể từ', 'dựa trên', 'tùy theo',
      'tiếp theo', 'cả các', 'ý nghĩa', 'vì sao', 'tại sao', 'ngày sau',
      'thứ một', 'hội đồng', 'hợp đồng', 'lao động', 'yêu cầu', 'anh em',
      'anh chị', 'ông bà', 'cô ấy', 'anh ấy', 'chị ấy', 'thậm chí',
      'gần như', 'hầu như', 'dường như', 'cũng như', 'giống như',
      'ví dụ', 'thời gian', 'trẻ em', 'một số', 'một cách', 'thế giới',
      'thế hệ', 'nhờ vào', 'người ta', 'ngôn từ', 'thay vì', 'chính vì',
      'mới có', 'ngày trước', 'phía trước', 'phía sau', 'phía trên',
    },
  ),
  'en': LineRule(
    16,
    18,
    opens: {
      'and', 'but', 'which', 'especially', 'including', 'though', 'so', //
      'although', 'or', 'however', 'who', 'where', 'while', 'because', 'if',
      'when', 'then', 'since', 'unless', 'until', 'whereas', 'therefore',
      'after', 'before', 'that', 'otherwise', 'meaning',
    },
    leans: {
      'in', 'on', 'at', 'for', 'with', 'from', 'by', 'to', 'of', 'as', //
      'about', 'into', 'through', 'during', 'under', 'between', 'without',
      'we', 'they', 'he', 'she', 'i', 'you', 'it', 'there', 'this', 'what',
      'how',
    },
    holds: {
      'a', 'an', 'the', 'of', 'in', 'on', 'at', 'for', 'with', 'from', //
      'by', 'to', 'as', 'into', 'about', 'and', 'but', 'or', 'so', 'if',
      'when', 'because', 'that', 'which', 'who', 'where', 'while', 'is',
      'are', 'was', 'were', 'be', 'been', 'will', 'would', 'can', 'could',
      'should', 'may', 'might', 'must', 'have', 'has', 'had', 'do', 'does',
      'did', 'not', "don't", "doesn't", "can't", "won't", 'my', 'your',
      'our', 'their', 'his', 'her', 'its', 'this', 'these', 'those', 'i',
      'we', 'they', 'he', 'she', 'you', 'very', 'more', 'most', 'mr', 'ms',
      "i'm", "it's", "we're", "they're", "you're", "i'll", "we'll", 'no',
    },
    whole: {
      'so that', 'as well', 'even though', 'even if', 'such as', 'rather than',
      'more than', 'less than', 'because of', 'out of', 'instead of', //
      'and then', 'and so', 'make sure', 'going to', 'have to', 'need to',
      'want to', 'used to', 'able to', 'kind of', 'sort of', 'lot of',
    },
  ),
  'de': LineRule(
    16,
    18,
    opens: {
      'dass', 'um', 'aber', 'da', 'wenn', 'wo', 'obwohl', 'weil', 'indem', //
      'welches', 'welche', 'welcher', 'bevor', 'während', 'nachdem',
      'sondern', 'darunter', 'wobei', 'womit', 'ob', 'doch', 'und', 'oder',
      'denn', 'damit', 'deshalb', 'also', 'was', 'falls', 'sodass',
    },
    leans: {
      'in', 'im', 'auf', 'mit', 'bei', 'beim', 'für', 'von', 'vom', 'zu', //
      'zum', 'zur', 'an', 'am', 'nach', 'aus', 'durch', 'über', 'unter',
      'ohne', 'als', 'wie', 'wir', 'ich', 'sie', 'er', 'es', 'dann',
    },
    // A clause ends with its verb.
    rests: {
      'werden', 'wird', 'wurde', 'wurden', 'worden', 'haben', 'hat', //
      'habe', 'hatte', 'sind', 'ist', 'war', 'waren', 'sein', 'können',
      'kann', 'könnte', 'müssen', 'muss', 'sollen', 'sollte', 'wollen',
      'möchte', 'machen', 'gemacht',
    },
    holds: {
      'der', 'die', 'das', 'den', 'dem', 'des', 'ein', 'eine', 'einen', //
      'einem', 'einer', 'eines', 'in', 'im', 'auf', 'mit', 'bei', 'beim',
      'für', 'von', 'vom', 'zu', 'zum', 'zur', 'an', 'am', 'nach', 'aus',
      'durch', 'über', 'unter', 'ohne', 'und', 'oder', 'aber', 'dass',
      'weil', 'wenn', 'als', 'wie', 'um', 'ob', 'nicht', 'kein', 'keine',
      'keinen', 'sehr', 'mein', 'meine', 'unser', 'unsere', 'ihr', 'ihre',
      'sein', 'seine', 'dieser', 'diese', 'dieses', 'diesem', 'diesen',
      'wir', 'ich', 'er', 'es', 'denn', 'sondern', 'damit', 'da', 'obwohl',
      'ist', 'sind', 'war', 'hat', 'haben', 'wird',
    },
    // The verbs at the end of a clause stay with what they close.
    clings: {
      'worden', 'werden', 'wurde', 'wurden', 'kann', 'können', 'konnte', //
      'müssen', 'sollte',
    },
    whole: {'als ob', 'so dass', 'und zwar', 'nicht nur', 'zum beispiel'},
  ),
  'es': LineRule(
    19,
    21,
    opens: {
      'pero', 'aunque', 'además', 'incluso', 'sino', 'porque', 'que', //
      'dado', 'así', 'como', 'donde', 'si', 'mientras', 'según', 'y',
      'debido', 'luego', 'quien', 'cuando', 'ni', 'o', 'entonces', 'pues',
      'ya', 'para', 'e',
    },
    leans: {
      'en', 'con', 'de', 'del', 'por', 'a', 'al', 'entre', 'sin', 'sobre', //
      'desde', 'hasta', 'se', 'no', 'nos', 'yo', 'ellos', 'esto', 'es',
      'el', 'la', 'los', 'las',
    },
    holds: {
      'el', 'la', 'los', 'las', 'un', 'una', 'unos', 'unas', 'lo', 'le', //
      'les', 'se', 'me', 'te', 'nos', 'de', 'del', 'en', 'con', 'por',
      'para', 'a', 'al', 'entre', 'sin', 'sobre', 'desde', 'hasta', 'y',
      'e', 'o', 'u', 'ni', 'que', 'pero', 'porque', 'si', 'cuando', 'como',
      'donde', 'aunque', 'mientras', 'no', 'muy', 'más', 'su', 'sus', 'mi',
      'tu', 'nuestro', 'nuestra', 'este', 'esta', 'estos', 'estas', 'ese',
      'esa', 'es', 'son', 'ha', 'han', 'hemos', 'he', 'sino', 'según',
      'está', 'están', 'fue', 'ser',
    },
    whole: {
      'así que', 'ya que', 'para que', 'sin embargo', 'por ejemplo', //
      'lo que', 'el que', 'la que', 'los que', 'las que', 'hay que',
      'tiene que', 'tenemos que', 'más que', 'tal como', 'dado que',
      'además de', 'debido a', 'creo que', 'es que', 'en que', 'así como',
    },
  ),
  'pt': LineRule(
    17,
    19,
    opens: {
      'mas', 'e', 'incluindo', 'pois', 'que', 'embora', 'então', 'porém', //
      'apesar', 'como', 'portanto', 'quando', 'enquanto', 'onde', 'além',
      'ou', 'porque', 'se', 'já', 'depois', 'para', 'principalmente',
      'especialmente', 'nem',
    },
    leans: {
      'em', 'no', 'na', 'nos', 'nas', 'com', 'de', 'do', 'da', 'dos', //
      'das', 'por', 'pelo', 'pela', 'ao', 'à', 'sem', 'sobre', 'entre',
      'até', 'não', 'ele', 'ela', 'eles', 'você', 'eu', 'a', 'o', 'os',
      'as', 'gente',
    },
    holds: {
      'o', 'a', 'os', 'as', 'um', 'uma', 'uns', 'umas', 'de', 'do', 'da', //
      'dos', 'das', 'em', 'no', 'na', 'nos', 'nas', 'com', 'por', 'pelo',
      'pela', 'para', 'pra', 'ao', 'à', 'aos', 'às', 'sem', 'sobre',
      'entre', 'até', 'e', 'ou', 'mas', 'que', 'se', 'quando', 'como',
      'onde', 'porque', 'pois', 'não', 'muito', 'mais', 'seu', 'sua',
      'seus', 'suas', 'meu', 'minha', 'nosso', 'nossa', 'este', 'esta',
      'esse', 'essa', 'é', 'são', 'foi', 'está', 'estão', 'tem', 'têm',
      'embora', 'enquanto', 'nem', 'ser', 'vai', 'vou', 'vamos',
    },
    whole: {
      'a gente', 'o que', 'os que', 'as que', 'para que', 'já que', //
      'por exemplo', 'no entanto', 'tem que', 'temos que', 'além de',
      'além disso', 'apesar de', 'acho que', 'é que', 'mais que',
      'depois de', 'assim que', 'assim como', 'do que', 'em que',
    },
  ),
  'ko': LineRule(
    11,
    13,
    opens: {
      '그리고', '하지만', '그런데', '근데', '그래서', '그러면', '그럼', //
      '그러니까', '또는', '혹은', '그러나', '따라서', '또한', '왜냐하면', '즉',
    },
    leans: {'이는', '그는', '우리는', '저는', '제가', '저희가', '지금', '다음'},
    closes: [
      '습니다', '습니까', '니다', '네요', '죠', '지요', '어요', '아요', //
      '해요', '예요', '에요', '거든요', '는데요', '는데', '은데', '인데',
      '한데', '지만', '니까', '으며', '하며', '이며', '려면', '으면',
      '하면', '되면', '다면', '라면', '면서', '하고', '있고', '했고',
      '이고', '되고', '해서', '돼서', '어서', '아서', '여서', '라서',
      '때문에',
    ],
    holds: {
      '이', '그', '저', '더', '안', '못', '제일', '가장', '아주', '매우', //
      '좀', '한', '두', '세', '네', '몇', '각', '새',
    },
    clings: {
      '수', '것', '거', '게', '걸', '때', '때문에', '있습니다', '없습니다', //
      '있는', '없는', '있고', '있으며', '않습니다', '않고', '않는', '같습니다',
      '같아요', '있어요', '없어요', '있는데', '있다', '없다', '됩니다',
      '합니다', '주세요', '싶습니다', '보겠습니다', '것이', '것을', '것은',
      '것입니다', '겁니다', '거예요', '뿐만', '정도', '중', '후', '후에',
    },
  ),
  'ja': LineRule(
    38,
    42,
    letters: true,
    opens: {
      'それで', 'それから', 'そして', 'しかし', 'ただし', 'ただ', 'また', //
      'または', 'だから', 'なので', 'ですので', 'ですから', 'でも', 'けれども',
      'つまり', 'さらに', 'その', 'それ', 'この', 'これ', 'こちら', 'そちら',
      'ここ', 'そこ', 'あの', 'あと', 'えっと', 'えーと', 'えー', 'じゃあ',
      'では', 'まず', '次に', '例えば', '特に', '現在', '今後', '私',
      '一方', '我々', '弊社', '御社',
    },
    closes: [
      'ますけれども', 'ですけれども', 'ますけども', 'ですけども', 'ますけど', //
      'ですけど', 'けれども', 'けれど', 'けど', 'ますので', 'ですので', 'ので',
      'のに', 'ですから', 'ますから', 'たから', 'るから', 'いから', 'だから',
      'ますが', 'ですが', 'でしたが', 'ましたが', 'せんが', 'ましょうか',
      'でしょうか', 'ましょう', 'でしょう', 'ますか', 'ですか', 'ますよね',
      'ですよね', 'ますよ', 'ですよ', 'ますね', 'ですね', 'ましたね', 'ました',
      'でした', 'ません', 'ます', 'です', 'ください', 'であり', 'ており',
      'まして', 'しまして', 'でして', 'たり', 'れば', 'たら', 'ても', 'ながら',
      'として', 'によると', 'により', 'について', 'に関して', 'ために', 'ため',
    ],
    rests: {
      'は', 'が', 'を', 'に', 'で', 'と', 'も', 'から', 'まで', 'より', //
      'へ', 'には', 'では', 'とは', 'にも', 'でも', 'って', 'て', 'や', 'ら',
    },
    // What follows an ending and still belongs to it.
    clings: {
      'が', 'ね', 'よ', 'か', 'の', 'は', 'を', 'に', 'で', 'と', 'も', 'な', //
      'け', 'さ', 'し', 'て', 'た', 'ら', 'り', 'る', 'れ', 'ま', 'ん', 'っ',
      'い', 'う', 'え', 'お', 'く', 'き', 'ず', 'ば', 'へ', 'や', 'ゃ', 'ゅ',
      'ょ', 'ー', 'ぁ', 'ぃ', 'ぇ', 'ぉ', 'せ', 'だ', 'み', 'む', 'め', 'げ',
      'ご', 'つ', 'す', 'ち', 'ろ', 'わ', 'ぐ', 'べ', 'ど', 'じ',
    },
  ),
  'zh': LineRule(
    26,
    29,
    letters: true,
    opens: {
      '但是', '但', '並且', '并且', '而且', '因為', '因为', '所以', '然後', //
      '然后', '或者', '因此', '比如', '那麼', '那么', '而不是', '尤其',
      '特別是', '特别是', '其中', '儘管', '尽管', '以及', '如果', '雖然',
      '虽然', '不過', '不过', '另外', '同時', '同时', '例如', '就是說',
      '就是说', '還有', '还有', '由於', '由于', '除了', '只要', '只有',
      '接下來', '接下来', '首先', '最後', '最后', '包括', '意思是', '於是',
      '于是', '否則', '否则',
    },
    leans: {
      '我們', '我们', '他們', '他们', '你們', '你们', '這個', '这个', '那個', //
      '那个', '這些', '这些', '那些', '大家', '現在', '现在', '可以', '需要',
      '應該', '应该', '已經', '已经', '目前', '今天', '關於', '关于',
      '這', '这', '它',
    },
    rests: {'的話', '的话', '吧', '呢', '嗎', '吗', '啊', '的時候', '的时候'},
    clings: {
      '的', '了', '吧', '呢', '嗎', '吗', '啊', '們', '们', '着', '著', '過', //
      '过', '地', '得',
    },
    // Characters after which one of the words above is part of another.
    holds: {
      '的', '是', '不', '很', '其', '在', '和', '與', '与', '或', '把', '被', //
      '對', '对', '從', '从', '向', '這', '这', '那', '一', '每', '就', '也',
      '都', '有', '沒', '没', '更', '最', '會', '会', '要', '能', '存', '現',
      '现', '所', '正', '實', '实', '還', '还', '而', '但', '為', '为', '以',
    },
  ),
  'fr': LineRule(
    18,
    21,
    opens: {
      'et', 'mais', 'que', 'qui', 'où', 'donc', 'car', 'parce', 'si', //
      'quand', 'lorsque', 'puis', 'ou', 'alors', 'comme', 'dont', 'puisque',
      'ainsi', 'notamment', 'pour',
    },
    leans: {'dans', 'avec', 'sur', 'par', 'en', 'à', 'de', 'sans', 'pendant'},
    holds: {
      'le', 'la', 'les', 'un', 'une', 'des', 'du', 'de', 'à', 'au', 'aux', //
      'en', 'dans', 'avec', 'sur', 'par', 'pour', 'sans', 'et', 'ou',
      'mais', 'que', 'qui', 'si', 'ne', 'pas', 'très', 'plus', 'ce',
      'cette', 'ces', 'son', 'sa', 'ses', 'notre', 'nos', 'votre', 'je',
      'tu', 'il', 'elle', 'on', 'nous', 'vous', 'ils', 'elles', 'est',
      'sont', 'a', 'ont', 'se', 'parce', 'où', 'comme', 'quand', 'dont',
    },
  ),
  'it': LineRule(17, 20),
  'ru': LineRule(14, 16),
  'nl': LineRule(17, 19),
  'pl': LineRule(14, 16),
  'tr': LineRule(13, 14),
  'uk': LineRule(14, 16),
  'sv': LineRule(15, 17),
  'th': LineRule(69, 78, letters: true),
  'id': LineRule(14, 16),
  'ms': LineRule(15, 17),
  'tl': LineRule(19, 22),
  'hi': LineRule(18, 21),
  'bn': LineRule(14, 16),
  'ar': LineRule(14, 16),
  'fa': LineRule(17, 19),
  'he': LineRule(13, 14),
};

final _hangul = RegExp(r'\p{Script=Hangul}', unicode: true);
final _kana = RegExp(
  r'[\p{Script=Hiragana}\p{Script=Katakana}]',
  unicode: true,
);
final _han = RegExp(r'[\p{Script=Han}々]', unicode: true);
final _hiragana = RegExp(r'\p{Script=Hiragana}', unicode: true);
final _latin = RegExp(r'\p{Script=Latin}', unicode: true);
final _letter = RegExp(r'[\p{L}\p{M}\p{N}]', unicode: true);
final _digit = RegExp(r'\p{N}', unicode: true);
final _edge = RegExp(r'^[^\p{L}\p{N}]+|[^\p{L}\p{M}\p{N}]+$', unicode: true);
final _token = RegExp(r'\S+');
// "3.5" and "v.v." end no sentence: a point counts only at the end of a word.
final _sentenceEnd = RegExp('[.!?…。！？]["\'”’»)」』]*\$');
final _clauseEnd = RegExp('[,;:、，；：]["\'”’»)」』]*\$');
final _byScript = <String, RegExp>{
  for (final (code, script) in const [
    ('th', 'Thai'),
    ('hi', 'Devanagari'),
    ('bn', 'Bengali'),
    ('he', 'Hebrew'),
  ])
    code: RegExp('\\p{Script=$script}', unicode: true),
};

/// Vietnamese words for numbers: "hai trăm năm mươi" is one number.
const _viNumbers = {
  'không', 'một', 'hai', 'ba', 'bốn', 'năm', 'sáu', 'bảy', 'tám', 'chín', //
  'mười', 'mươi', 'mốt', 'tư', 'lăm', 'trăm', 'nghìn', 'ngàn', 'triệu',
  'tỷ', 'tỉ', 'linh', 'lẻ', 'rưỡi', 'phẩy', 'phần',
};

/// Language [text] is written in, among [langs], the languages of the
/// meeting; any language with a rule when that is empty.
String lineLanguage(String text, List<String> langs) {
  if (langs.length == 1) return langs.single;
  bool may(String l) => langs.isEmpty || langs.contains(l);
  int count(RegExp r) => r.allMatches(text).length;
  final latin = count(_latin);
  final han = count(_han), kana = count(_kana), hangul = count(_hangul);
  if ((han + kana + hangul) * 2 > latin) {
    if (hangul > han + kana && may('ko')) return 'ko';
    if (kana > 0 && may('ja')) return 'ja';
    if (may('zh')) return 'zh';
    if (may('ja')) return 'ja';
    return langs.firstOrNull ?? 'zh';
  }
  for (final e in _byScript.entries) {
    if (may(e.key) && count(e.value) > latin) return e.key;
  }
  // The same letters: told apart by the small words each language uses,
  // and Vietnamese by its spelling.
  var best = '', most = 0;
  final words = [
    for (final m in _token.allMatches(text.toLowerCase()))
      m[0]!.replaceAll(_edge, ''),
  ];
  for (final MapEntry(key: code, value: rule) in lineRules.entries) {
    if (!may(code) || rule.letters || code == 'ko' || rule.holds.isEmpty) {
      continue;
    }
    final n = words
        .where((w) => rule.holds.contains(w) || rule.opens.contains(w))
        .length;
    if (n > most) (best, most) = (code, n);
  }
  if (may('vi')) {
    final c = vietnameseCheck(text);
    final marked = _vietnameseOnly.allMatches(text.toLowerCase()).length;
    if (c.words > 0 && c.odd * 5 < c.words && marked * 8 > c.words) return 'vi';
  }
  if (best.isNotEmpty) return best;
  return langs
          .where((l) => !const {'ja', 'ko', 'zh'}.contains(l))
          .firstOrNull ??
      langs.firstOrNull ??
      'en';
}

/// Letters no other supported language has.
final _vietnameseOnly = RegExp(
  '[ăđơưạảấầẩẫậắằẳẵặẹẻẽếềểễệỉịọỏốồổỗộớờởỡợụủứừửữựỳỵỷỹ]',
);

/// A place where [text] may be broken: before character [at], after [size]
/// words (or characters) from the start.
typedef _Place = ({int at, int size, double worth, bool full});

/// The ranges of [text] that make its lines, one after the other: a single
/// one when it is short enough, or when it holds no good place to break.
/// [pause] gives the seconds the speaker was silent before a character,
/// when that is known.
List<({int start, int end})> breakLines(
  String text,
  String language, {
  double Function(int at)? pause,
}) {
  final rule = lineRules[language] ?? _plain;
  final places = rule.letters
      ? _letterPlaces(text, rule, language)
      : _wordPlaces(text, rule, language);
  final total = places.length;
  // The last entry is the end of the text, not a place to break.
  if (total < 2) return [(start: 0, end: text.length)];
  final size = places.last.size;
  // A little over is better than a last line of two words.
  final most = (rule.to * 1.12).round();
  final least = (rule.from * .7).round();
  final early = (rule.from * .4).round();
  final shortest = (rule.from * .2).ceil();

  final out = <({int start, int end})>[];
  var from = 0, done = 0;
  while (size - done > most) {
    _Place? best;
    var bestWorth = double.negativeInfinity;
    for (final p in places) {
      final n = p.size - done;
      if (p.at <= from || n < early) continue;
      if (n > most || p.at >= text.length) break;
      final silent = pause?.call(p.at) ?? 0;
      // Too short, unless a whole sentence or a clear pause ends here.
      if (n < least && !p.full && silent < .3) continue;
      var worth = p.worth;
      if (silent >= .1) worth += 1 + 3 * (silent.clamp(.1, .5) - .1) / .4;
      final off = n < rule.from
          ? rule.from - n
          : n > rule.to
          ? n - rule.to
          : 0;
      worth -= 4 * off / rule.from;
      if (size - p.size < shortest) worth -= 3;
      if (worth > bestWorth) (best, bestWorth) = (p, worth);
    }
    // No place fits. Words can still be parted anywhere but inside a phrase;
    // letters without a sign of where a word ends are left together.
    if (best == null || (rule.letters && bestWorth < -1)) {
      final next = places
          .where(
            (p) =>
                p.size - done > most &&
                p.at < text.length &&
                p.worth >= (rule.letters ? .5 : -1) &&
                size - p.size >= shortest,
          )
          .firstOrNull;
      if (next == null) break;
      best = next;
    }
    out.add((start: from, end: best.at));
    from = best.at;
    done = best.size;
  }
  out.add((start: from, end: text.length));
  return out;
}

/// Whether a line may end after [text], as long as it is, when [next] is
/// said after it: at the end of a sentence or a clause once it is long
/// enough for [language], and anywhere between two words when it is too long.
bool lineIsFull(String text, String next, String? language) {
  final rule = lineRules[language] ?? _plain;
  final places = rule.letters
      ? _letterPlaces('$text$next', rule, language ?? '')
      : _wordPlaces('$text$next', rule, language ?? '');
  final here = places
      .where((p) => p.at >= text.trimRight().length && p.at <= text.length + 1)
      .firstOrNull;
  // Null: inside a word, or where the language gives no hint.
  if (here == null || here.at >= '$text$next'.length) return false;
  if (here.size < (rule.from * .7).round()) return false;
  if (here.full) return true;
  if (here.size < rule.from) return false;
  return here.worth >= (here.size > rule.to * 1.12 ? -1 : 1.5);
}

/// Where [text] is best parted near [share] (0-1) of its length, for two
/// people who speak one after the other in it: at most a few words away, and
/// rather where a sentence or a clause ends. Null when there is no place.
int? placeNear(String text, double share, String language) {
  final rule = lineRules[language] ?? _plain;
  final places = rule.letters
      ? _letterPlaces(text, rule, language)
      : _wordPlaces(text, rule, language);
  final size = places.last.size;
  final aim = share * size;
  // About a second and a half of speech.
  final reach = rule.from / 4;
  int? best;
  var bestWorth = double.negativeInfinity;
  for (final p in places) {
    final off = (p.size - aim).abs();
    if (p.at >= text.length || p.size == 0 || off > reach) continue;
    final worth = p.worth - 6 * off / reach;
    if (worth > bestWorth) (best, bestWorth) = (p.at, worth);
  }
  return best;
}

/// How much [text] says, in words: East Asian writing, which has no spaces,
/// counts two signs as one.
int spokenSize(String text) {
  final signs =
      _han.allMatches(text).length +
      _kana.allMatches(text).length +
      _hangul.allMatches(text).length;
  final words = _token
      .allMatches(text)
      .where((m) => _latin.hasMatch(m[0]!))
      .length;
  return words + signs ~/ 2;
}

/// The lines of [text] as they are shown.
List<String> linesOf(String text, List<String> langs) => [
  for (final r in breakLines(text, lineLanguage(text, langs)))
    text.substring(r.start, r.end).trim(),
];

List<_Place> _wordPlaces(String text, LineRule rule, String language) {
  final tokens = _token.allMatches(text).toList();
  final bare = [
    for (final m in tokens) m[0]!.toLowerCase().replaceAll(_edge, ''),
  ];
  final out = <_Place>[];
  var size = 0;
  for (var i = 0; i < tokens.length; i++) {
    if (bare[i].isNotEmpty) size++;
    if (i + 1 == tokens.length) break;
    final a = bare[i], b = bare[i + 1], raw = tokens[i][0]!;
    final sentence = _sentenceEnd.hasMatch(raw);
    var worth = 0.0;
    if (sentence) {
      worth = 6;
    } else if (_clauseEnd.hasMatch(raw)) {
      worth = 3;
    } else {
      final number = language == 'vi'
          ? _viNumbers.contains(a) && _viNumbers.contains(b)
          : false;
      if (number ||
          _digit.hasMatch(a) ||
          rule.holds.contains(a) ||
          rule.clings.contains(b) ||
          rule.whole.contains('$a $b') ||
          (language == 'vi' && vietnameseWords.contains('$a $b'))) {
        worth = -4;
      } else if (rule.opens.contains(b)) {
        worth = 2.5;
      } else if (rule.closes.any(a.endsWith)) {
        worth = 2.5;
      } else if (rule.rests.contains(a)) {
        worth = 1.5;
      } else if (rule.leans.contains(b)) {
        worth = 1;
      } else if (language == 'vi') {
        // Most Vietnamese words have two syllables (thiết kế) and nothing
        // shows it: only broken here for want of anything better.
        worth = -1;
      }
    }
    out.add((
      at: tokens[i + 1].start,
      size: size,
      worth: worth,
      full: sentence,
    ));
  }
  out.add((at: text.length, size: size, worth: 0, full: true));
  return out;
}

List<_Place> _letterPlaces(String text, LineRule rule, String language) {
  final out = <_Place>[];
  var size = 0;
  for (var i = 0; i < text.length; i++) {
    final c = text[i];
    final foreign = _latin.hasMatch(c) || _digit.hasMatch(c);
    // A name or number in other letters counts as one.
    final goesOn =
        foreign &&
        i > 0 &&
        (_latin.hasMatch(text[i - 1]) || _digit.hasMatch(text[i - 1]));
    if (_letter.hasMatch(c) && !goesOn) size++;
    if (i + 1 >= text.length) break;
    final next = text[i + 1];
    // Punctuation and spaces stay at the end of a line.
    if (!_letter.hasMatch(next) && !_opening.contains(next)) continue;
    final before = text.substring(0, i + 1).trimRight();
    if (before.isEmpty) continue;
    double? worth;
    var sentence = false;
    if (_sentenceEnd.hasMatch(before)) {
      if (!(_digit.hasMatch(next) && c == '.')) {
        worth = 6;
        sentence = true;
      }
    } else if (_clauseEnd.hasMatch(before)) {
      worth = 3;
    } else if (language == 'ja') {
      worth = _japanesePlace(text, i + 1, rule);
    } else if (language == 'zh') {
      worth = _chinesePlace(text, i + 1, rule);
    } else if (c == ' ') {
      worth = 1.5;
    }
    if (worth == null) continue;
    out.add((at: i + 1, size: size, worth: worth, full: sentence));
  }
  out.add((at: text.length, size: size, worth: 0, full: true));
  return out;
}

const _opening = {'「', '『', '（', '(', '“', '《', '【'};

/// Japanese words run together, but a phrase ends in hiragana (a particle
/// or an ending) and the next mostly begins with kanji, katakana or one of a
/// few words. Null: may be inside a word.
double? _japanesePlace(String text, int at, LineRule rule) {
  final prev = text[at - 1];
  if (!_hiragana.hasMatch(prev)) return null;
  final next = text[at];
  final rest = text.substring(at);
  final before = text.substring(0, at);
  final opens = rule.opens.any(rest.startsWith);
  final closes = rule.closes.any(before.endsWith);
  if (_hiragana.hasMatch(next)) {
    // Both sides must say so: いま|した must stay whole.
    if (!opens) return null;
    if (closes) return 3.5;
    return rule.rests.any(before.endsWith) && !rule.clings.contains(prev + next)
        ? 1
        : null;
  }
  if (closes) return opens ? 3.5 : 3;
  // The object and its verb.
  if (prev == 'を') return .5;
  // One hiragana between kanji is the inside of a word (取り組み) unless it
  // is a particle; お and ご belong to what follows, の joins two nouns.
  if (prev == 'の') return -.5;
  if (prev == 'お' || prev == 'ご') return null;
  if (opens && rule.rests.any(before.endsWith)) return 2.5;
  if (rule.rests.any(before.endsWith)) return 1.5;
  final two = at >= 2 && _hiragana.hasMatch(text[at - 2]);
  return two ? 0 : null;
}

/// Chinese gives no sign of where a word ends, so a line is broken only next
/// to words that open or close a clause.
double? _chinesePlace(String text, int at, LineRule rule) {
  final prev = text[at - 1];
  final rest = text.substring(at);
  final before = text.substring(0, at);
  if (rule.clings.contains(text[at])) return null;
  if (prev == ' ') return 1.5;
  final held = rule.holds.contains(prev);
  if (!held && rule.opens.any(rest.startsWith)) return 2.5;
  if (rule.rests.any(before.endsWith)) return 1.5;
  // Done, but its object may follow; and not 了 of 了解, 為了.
  if (prev == '了') return held || text[at] == '解' ? null : .5;
  if (!held && rule.leans.any(rest.startsWith)) return 1;
  return null;
}
