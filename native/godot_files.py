"""Godot-only file adapter: atomic creation or explicitly confirmed replacement."""
import base64, hashlib, json, math, os, re, sqlite3, sys, tempfile
from pathlib import Path
from portraits import read_raster, normalize_raster, MAX_PNG_BYTES
MAX_SAVE = 12 * 1024 * 1024
# Leave room for the campaign and its formatted JSON envelope.
MAX_PORTRAIT_BASE64 = MAX_SAVE - 2 * 1024 * 1024

def portrait_character_aliases():
    catalog = json.loads((Path(__file__).resolve().parent / 'data' / 'character-identities.json').read_text(encoding='utf-8'))
    return {entry['legacyId']: entry['id'] for entry in catalog if entry.get('legacyId')}

def prepare_portraits(meta, allowed):
    if meta is None: return {'version': 1, 'characters': {}}
    if not isinstance(meta, dict) or meta.get('version') != 1 or not isinstance(meta.get('characters'), dict):
        raise ValueError('保存画像の形式が不正です')
    aliases = portrait_character_aliases()
    canonical = lambda value: aliases.get(value, value)
    character_ids = [canonical(value) for value in meta['characters']]
    if len(set(character_ids)) != len(character_ids) or not set(character_ids).issubset({canonical(value) for value in allowed}):
        raise ValueError('保存画像のキャラIDが不正です')
    entries = list(meta['characters'].values())
    if 'wardrobe' in meta:
        wardrobe = meta['wardrobe']
        if not isinstance(wardrobe, dict) or wardrobe.get('id') not in allowed or not str(wardrobe['id']).endswith('_registered'):
            raise ValueError('立ち絵スロットの隊員が不正です')
        if type(wardrobe.get('active')) is not int or wardrobe['active'] not in range(3):
            raise ValueError('選択中の立ち絵スロットが不正です')
        others = wardrobe.get('others')
        if not isinstance(others, dict) or not set(others) <= {str(i) for i in range(3) if i != wardrobe['active']}:
            raise ValueError('立ち絵スロットの形式が不正です')
        entries.extend(others.values())
    for entry in entries:
        if not isinstance(entry, dict) or not isinstance(entry.get('png'), str) or len(entry['png']) > 4*((MAX_PNG_BYTES+2)//3):
            raise ValueError('保存画像のサイズが不正です')
        raw = base64.b64decode(entry['png'], validate=True)
        if hashlib.sha256(raw).hexdigest() != entry.get('sha256'): raise ValueError('保存画像が破損しています')
        normalize_raster(raw, stored=True)
        framing = entry.get('framing', {'zoom': 1, 'x': 0, 'y': 0})
        if not isinstance(framing, dict) or set(framing) != {'zoom', 'x', 'y'}:
            raise ValueError('画像の表示位置が不正です')
        for key, low, high in [('zoom', 1, 4), ('x', -1, 1), ('y', -1, 1)]:
            value = framing[key]
            if type(value) not in (int, float) or not math.isfinite(value) or not low <= value <= high:
                raise ValueError('画像の表示位置が不正です')
    return meta

def encoded_save(data):
    raw = (json.dumps(data, ensure_ascii=False, indent=2)+chr(10)).encode('utf-8')
    if len(raw) > MAX_SAVE: raise ValueError('保存サイズ超過')
    return raw

def operation_temp(path, operation):
    if not isinstance(operation, str) or not re.fullmatch(r'[0-9a-f]{32}', operation):
        raise ValueError('保存要求の識別子が不正です')
    return path.parent / ('.5525-save-' + operation + '.tmp')

def publish_new(temp, path):
    if os.name == 'nt':
        # Windows rename fails when destination exists, including a competing
        # creator, without requiring filesystem hard-link support.
        os.rename(temp, path)
    else:
        os.link(temp, path)  # POSIX rename overwrites: never use it here.

def resolved_save_target(path, *, create_parent=False, expected_target=None):
    """Pin sibling publication to the real parent, including AppData redirection.

    Resolve the parent only: replacing a final symlink must not silently replace
    the file it points to. The user-facing logical path remains the receipt path.
    """
    logical = Path(path)
    if logical.suffix.lower() != '.json': raise ValueError('JSONファイル名を指定してください')
    if create_parent: logical.parent.mkdir(parents=True, exist_ok=True)
    resolved = logical.parent.resolve(strict=create_parent) / logical.name
    if expected_target is not None:
        if not isinstance(expected_target, str) or not Path(expected_target).is_absolute():
            raise ValueError('保存先の確認情報が不正です')
        if os.path.normcase(str(resolved)) != os.path.normcase(expected_target):
            raise ValueError('確認後に保存先の実体が変わりました。保存先を選び直してください。')
    return resolved

def write_target(path):
    path = resolved_save_target(path)
    if not path.exists(): return {'exists': False, 'resolved_target': str(path)}
    if not path.is_file(): raise ValueError('保存先に通常ファイルを指定してください')
    if path.stat().st_size > MAX_SAVE: raise ValueError('既存ファイルが大きすぎます')
    return {'exists': True, 'sha256': hashlib.sha256(path.read_bytes()).hexdigest(), 'resolved_target': str(path)}

def publish_replace(temp, path, expected_sha256):
    current = write_target(path)
    if not current['exists'] or current['sha256'] != expected_sha256:
        raise ValueError('確認後に保存先の内容が変わりました。保存先を選び直してください。')
    os.replace(temp, path)  # Complete, flushed sibling file becomes visible atomically.

def write_save(path, data, operation=None, overwrite=False, expected_sha256=None, resolved_target=None):
    path = Path(path)
    if path.suffix.lower() != '.json': raise ValueError('JSONファイル名を指定してください')
    if type(overwrite) is not bool: raise ValueError('上書き確認が不正です')
    if overwrite and (not isinstance(expected_sha256, str) or not re.fullmatch(r'[0-9a-f]{64}', expected_sha256)):
        raise ValueError('上書きには保存先の確認が必要です')
    raw = encoded_save(data)
    path = resolved_save_target(path, create_parent=True, expected_target=resolved_target)
    temp = None
    try:
        if operation is not None:
            candidate = operation_temp(path, operation)
            f = candidate.open('xb')
            temp = candidate
        else:
            f = tempfile.NamedTemporaryFile('wb', dir=path.parent, delete=False)
            temp = Path(f.name)
        with f:
            f.write(raw); f.flush(); os.fsync(f.fileno())
        if overwrite: publish_replace(temp, path, expected_sha256)
        else: publish_new(temp, path)
        return hashlib.sha256(raw).hexdigest()
    finally:
        if temp is not None: temp.unlink(missing_ok=True)

def write_new(path, data, operation=None):
    # Low-level creation remains exclusive; UI-confirmed saves use write_save.
    return write_save(path, data, operation)

def recover_write(path, data, operation, resolved_target=None):
    logical = str(path)
    if resolved_target is not None:
        if not isinstance(resolved_target, str) or not Path(resolved_target).is_absolute() or Path(resolved_target).name != Path(path).name:
            raise ValueError('保存先の確認情報が不正です')
        # Recovery uses the same already-pinned destination as publication, even
        # if the logical directory was retargeted after the helper terminated.
        path = Path(resolved_target)
    else:
        path = resolved_save_target(path)
    temp = operation_temp(path, operation)
    expected = encoded_save(data)
    # Only after this helper PID terminated. Never delete the target.
    temp.unlink(missing_ok=True)
    if path.exists():
        if path.stat().st_size == len(expected) and path.read_bytes() == expected:
            return {'path':logical, 'outcome':'saved', 'recovered':True}
        return {'path':logical, 'outcome':'not_saved', 'reason':'保存先には別の内容が残っています。今回の保存完了は確認できません。'}
    return {'path':logical, 'outcome':'not_saved', 'reason':'保存されていません。別名または別の場所へ保存できます。'}

def run(r):
    if r.get('profile_dir') and (r['action'].startswith('first_') or r['action'] in ('read','write','recover_write','slot_read','slot_write')):
        from first_journey import handle
        if r['action']=='first_death' and r.get('portrait') is not None:
            prepare_portraits({'version':1,'characters':{'player':r['portrait']}}, ['player'])
        return handle(r, file_operation, write_save, prepare_portraits, MAX_SAVE)
    return file_operation(r)


def file_operation(r):
    if r['action']=='portrait':
        raw=read_raster(r['path'])
        png=base64.b64encode(raw).decode('ascii')
        retained=r.get('retainedPortraitChars',0)
        if type(retained) is not int or retained<0 or retained+len(png)>MAX_PORTRAIT_BASE64:
            raise ValueError('人物画像の合計サイズが上限を超えます。小さい画像を選ぶか、別の人物の画像を解除してください。')
        return {'sha256':hashlib.sha256(raw).hexdigest(),'png':png}
    if r['action']=='read':
        path=Path(r['path'])
        if path.stat().st_size>MAX_SAVE: raise ValueError('保存サイズ超過')
        data=json.loads(path.read_text(encoding='utf-8-sig'))
        if not isinstance(data,dict): raise ValueError('保存形式が不正です')
        if data.get('format')=='5525-ended-journey':
            raise ValueError('この旅は初代の死亡により終了しました。')
        # Character membership belongs to the incoming save, not the currently
        # open/new game's roster. Full campaign validation still precedes adoption.
        state=data.get('state')
        saved_characters=state.get('characters') if isinstance(state,dict) else None
        allowed=saved_characters.keys() if data.get('format')=='5525-native-campaign' and isinstance(saved_characters,dict) else r.get('allowed',[])
        data['nativePortraits']=prepare_portraits(data.get('nativePortraits'),allowed)
        return data
    if r['action']=='write_target': return write_target(r['path'])
    if r['action']=='write':
        write_save(r['path'],r['data'],r.get('operation'),r.get('overwrite',False),r.get('expected_sha256'),r.get('resolved_target'));return {'path':r['path'], 'outcome':'saved'}
    if r['action']=='recover_write':return recover_write(r['path'],r['data'],r['operation'],r.get('resolved_target'))
    raise ValueError('Unknown file operation')
def player_error(error):
    if isinstance(error, FileNotFoundError): return 'ファイルが見つかりません。場所とファイル名を確認し、選び直してください。'
    if isinstance(error, PermissionError): return 'ファイルにアクセスできません。別の保存場所を選ぶか、アクセス権を確認してください。'
    if isinstance(error, FileExistsError): return '同名のファイルがあります。保存先を選び直して上書きを確認してください。'
    if isinstance(error, IsADirectoryError): return 'フォルダーではなくファイルを選んでください。'
    if isinstance(error, OSError): return 'ファイルを処理できませんでした。保存場所と空き容量を確認し、もう一度お試しください。'
    if isinstance(error, (json.JSONDecodeError, UnicodeError)): return 'ファイルを読み取れません。5525の進行セーブを選んでください。'
    # Only developer-authored validation messages can reach the player.
    if type(error) is ValueError and str(error) in PLAYER_VALIDATION_MESSAGES: return str(error)
    return 'ファイルの形式が正しくありません。5525の対応するファイルを選び直してください。'

PLAYER_VALIDATION_MESSAGES = {
    'この旅は初代の死亡により終了しました。','初代の選択を確定できません','進行の識別情報が不正です',
    '保存画像の形式が不正です', '保存画像のキャラIDが不正です', '保存画像のサイズが不正です', '保存画像が破損しています',
    '保存サイズ超過', '保存要求の識別子が不正です', 'JSONファイル名を指定してください', '保存先の確認情報が不正です',
    '確認後に保存先の実体が変わりました。保存先を選び直してください。', '保存先に通常ファイルを指定してください', '既存ファイルが大きすぎます',
    '確認後に保存先の内容が変わりました。保存先を選び直してください。', '上書き確認が不正です', '上書きには保存先の確認が必要です', '保存形式が不正です',
}
if __name__=='__main__':
    try: print(json.dumps({'ok':True,'data':run(json.loads(sys.stdin.readline()))},ensure_ascii=False))
    except (OSError,ValueError,KeyError,TypeError,sqlite3.Error) as e: print(json.dumps({'ok':False,'error':player_error(e)},ensure_ascii=False))
