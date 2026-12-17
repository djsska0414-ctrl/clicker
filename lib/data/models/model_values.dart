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
const sounds = {'wood':'우드 블록','bell':'벨','digital':'전자음'};
const padPolicies = {'fade_after_count_in':'카운트인 후 페이드','sustain':'계속 유지'};
const voicePacks = {'ko':'한국어','en':'영어','off':'보이스 끄기'};
const denominators = [2,4,8,16];
const bufferSizes = [64,128,256,512];
