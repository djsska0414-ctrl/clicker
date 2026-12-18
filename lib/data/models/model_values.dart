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

const denominators = [2,4,8,16];
const bufferSizes = [64,128,256,512];
