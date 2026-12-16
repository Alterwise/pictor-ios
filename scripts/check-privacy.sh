#!/bin/bash
# push 前的个人信息检查：扫所有受版本控制的文件和提交作者信息，
# 找本机路径、邮箱、签名证书名、Team ID、手机号这类不该进仓库的内容。扫到就列出来并返回失败。
#
# 本机自己的信息（家目录、用户名、git 邮箱）是运行时读出来比对的，不写进仓库。
# 允许出现的提交邮箱：GitHub 隐私邮箱，或者用 `git config --add pictor.allowedEmail <邮箱>` 在本机加的。
#
# 联系方式（社交账号链接、文档里的 @账号、二维码图片）默认也拦。作者自己愿意公开的，在本机放行：
#   git config --add pictor.allowedContact x.com/<账号>     # 链接，不带 https://
#   git config --add pictor.allowedContact @<账号>
#   git config --add pictor.allowedFile <仓库里的路径>       # 比如二维码图片
# 放行名单只在本机的 git 配置里，不进仓库。
set -uo pipefail

cd "$(dirname "$0")/.."
problems=0

report() {
    echo "  $1"
    problems=$((problems + 1))
}

echo "==> 检查文件内容"
files=()
while IFS= read -r -d '' f; do files+=("$f"); done < <(git ls-files -z)

scan() {
    local label=$1; shift
    local hits
    hits=$(grep -nIE "$@" -- "${files[@]}" 2>/dev/null || true)
    if [[ -n "$hits" ]]; then
        echo " [$label]"
        while IFS= read -r line; do report "$line"; done <<< "$hits"
    fi
}

scan "本机路径" '/Users/[A-Za-z0-9._-]+|/home/[A-Za-z0-9._-]+'
scan "邮箱" '[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+\.[A-Za-z0-9.-]*[A-Za-z]{2,}' \
    --exclude-dir=.git
scan "签名证书名" '(Apple Development|Apple Distribution|Developer ID Application|Mac Developer): [A-Za-z0-9]'
scan "Team ID" '\([A-Z0-9]{10}\)'
scan "手机号" '(^|[^0-9])1[3-9][0-9]{9}([^0-9]|$)'

user=$(id -un)
if [[ ${#user} -ge 3 ]]; then
    scan "本机用户名" -w -F "$user"
fi
mail=$(git config user.email || true)
if [[ -n "$mail" ]]; then
    scan "本机 git 邮箱" -F "$mail"
fi

echo "==> 检查联系方式"
allowed_contact=$(git config --get-all pictor.allowedContact || true)
allowed_files=$(git config --get-all pictor.allowedFile || true)

# 扫出来的每一处是「文件:行号:内容」，内容去掉开头的分隔字符后在放行名单里就跳过。
scan_contact() {
    local label=$1 pattern=$2; shift 2
    local line token printed=0
    while IFS= read -r line; do
        [[ -z "$line" ]] && continue
        token=$(sed -E 's/^[^:]*:[0-9]+://; s/^[^A-Za-z0-9@]//' <<< "$line")
        grep -qixF -- "$token" <<< "$allowed_contact" && continue
        if [[ $printed -eq 0 ]]; then echo " [$label]"; printed=1; fi
        report "$line"
    done < <(grep -noIE "$pattern" -- "$@" 2>/dev/null || true)
}

scan_contact "社交账号链接" '(^|[^A-Za-z0-9])(x|twitter|weibo|instagram|facebook|threads)\.(com|net)/[A-Za-z0-9_.]+' "${files[@]}"
md_files=()
for f in "${files[@]}"; do [[ "$f" == *.md ]] && md_files+=("$f"); done
if [[ ${#md_files[@]} -gt 0 ]]; then
    scan_contact "文档里的 @账号" '(^|[[:space:]]|[(（「“[])@[A-Za-z0-9_]{2,15}' "${md_files[@]}"
fi
printed=0
for f in "${files[@]}"; do
    shopt -s nocasematch
    if [[ "$f" =~ (qr|wechat|weixin|二维码)[^/]*\.(png|jpe?g|gif|webp|heic)$ ]]; then
        shopt -u nocasematch
        grep -qxF -- "$f" <<< "$allowed_files" && continue
        if [[ $printed -eq 0 ]]; then echo " [二维码图片]"; printed=1; fi
        report "$f"
    fi
    shopt -u nocasematch
done

echo "==> 检查提交作者和提交者邮箱"
allowed=$(git config --get-all pictor.allowedEmail || true)
while IFS= read -r email; do
    [[ -z "$email" ]] && continue
    [[ "$email" =~ @users\.noreply\.github\.com$ ]] && continue
    grep -qxF "$email" <<< "$allowed" && continue
    report "提交里有非隐私邮箱（共 $(git log --format='%ae%n%ce' | grep -cxF "$email") 处），可用 git log --format='%h %ae %ce' 查看"
done < <(git log --format='%ae%n%ce' | sort -u)

# Co-Authored-By 里的 Anthropic noreply 地址、GitHub 隐私邮箱不算个人信息；提交说明里其余的邮箱要报出来。
while IFS= read -r email; do
    [[ -z "$email" ]] && continue
    report "提交说明里有邮箱：$email"
done < <(git log --format='%B' | grep -oE '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}' \
    | grep -vE 'noreply@anthropic\.com$|@users\.noreply\.github\.com$' | sort -u || true)

if [[ $problems -gt 0 ]]; then
    echo "==> 发现 $problems 处可能的个人信息，先处理再 push。"
    exit 1
fi
echo "==> 没发现个人信息。"
