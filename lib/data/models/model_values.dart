import 'dart:convert';

typedef RowMap = Map<String, Object?>;

bool readFlag(Object? value) => switch (value) {
  true || 1 => true,
  false || 0 => false,
  _ => throw const FormatException('설정 값은 참 또는 거짓이어야 합니다.'),
};

List<int> readAccents(Object? value) =>
    ((value is String ? jsonDecode(value) : value) as List<Object?>).cast<int>();

const keys = ['C','C♯','D','D♯','E','F','F♯','G','G♯','A','A♯','B'];
const subdivisions = {
 'quarter':'기본 박',
 'eighth':'8분음표',
 'sixteenth':'16분음표',
 'triplet':'셋잇단음표',
 'dotted_eighth':'점8분음표',
};
const sounds = {
  'woodblock': '우드 블록',
  'beep': '전자음',
  'cowbell': '카우벨',
  'rimshot': '림샷',
};

// 이전에 저장한 클릭 음색도 같은 계열의 음원으로 재생한다.
String normalizeSound(String id) => switch (id) {
  'wood' => 'woodblock',
  'digital' => 'beep',
  'bell' => 'cowbell',
  _ => id,
};

const padPolicies = {'fade_after_count_in':'카운트인 후 페이드','sustain':'계속 유지'};
const voicePacks = {'en_male': '영어 남성', 'en_female': '영어 여성'};

String normalizeVoicePack(Object? id) =>
    id is String && voicePacks.containsKey(id) ? id : 'en_male';

// 표시 순서가 엔진의 보이스 큐 번호(0~4)와 같다.
const sectionTypeOrder = ['인트로', '벌스', '코러스', '브릿지', '섹션'];
const sectionTypes = [
  (defaultBars: 4, cueFile: 'intro', color: 0xFF60A5FA),
  (defaultBars: 8, cueFile: 'verse', color: 0xFF34D399),
  (defaultBars: 8, cueFile: 'chorus', color: 0xFFFF6363),
  (defaultBars: 4, cueFile: 'bridge', color: 0xFFC084FC),
  (defaultBars: 4, cueFile: 'section', color: 0xFFFBBF24),
];

int sectionCueIndexFor(String label) {
  final index = sectionTypeOrder.indexOf(label.trim());
  return index < 0 ? sectionTypeOrder.length - 1 : index;
}

int sectionDefaultBarsFor(String label) =>
    sectionTypes[sectionCueIndexFor(label)].defaultBars;

int sectionColorFor(String label) =>
    sectionTypes[sectionCueIndexFor(label)].color;

const denominators = [2,4,8,16];
const bufferSizes = [64,128,256,512];
