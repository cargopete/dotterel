#!/usr/bin/env bash
set -euo pipefail
# Usage: finish_hybrid.sh [input video] [chuff] [wind] [whistle] [output]
IN="${1:-variant_b.mp4}"
CHUFF="${2:-sfx_chuff.mp3}"
WIND="${3:-sfx_wind.mp3}"
WHISTLE="${4:-sfx_whistle.mp3}"
OUT="${5:-aurora_express_hybrid.mp4}"

ffmpeg -y -hide_banner -loglevel error \
  -i "$IN" -i "$CHUFF" -i "$WIND" -i "$WHISTLE" \
  -filter_complex "
[0:v]fps=24,scale=1920:1080:flags=lanczos,setsar=1,
curves=master='0/0 0.08/0.07 0.20/0.20 0.50/0.49 1/1',
colorbalance=rs=-0.035:gs=-0.005:bs=0.045:rm=-0.025:bm=0.03:rh=0.02:bh=-0.01,
format=gbrp,split=2[base][hi];
[hi]curves=all='0/0 0.55/0 0.8/0.55 1/1',gblur=sigma=28[glow];
[base][glow]blend=all_mode=screen:all_opacity=0.28,
vignette=angle=PI/7,
format=yuv420p,noise=c0s=5:c0f=t+u,
trim=end_frame=168,setpts=PTS-STARTPTS[v];
[1:a]aresample=48000,aformat=channel_layouts=stereo,volume=1.8,apad=whole_dur=7,atrim=0:7[ch];
[2:a]aresample=48000,aformat=channel_layouts=stereo,volume=3.0,apad=whole_dur=7,atrim=0:7[wi];
[3:a]aresample=48000,aformat=channel_layouts=stereo,lowpass=f=2600,volume=0.42,aecho=0.8:0.7:220|460:0.25|0.15,apad=whole_dur=7,atrim=0:7[wh];
[ch][wi][wh]amix=inputs=3:normalize=0:duration=first,
loudnorm=I=-16:TP=-1.5:LRA=11,
afade=t=in:st=0:d=0.15,afade=t=out:st=6.6:d=0.4,
aresample=48000,apad=whole_dur=7,atrim=0:7[a]
" \
  -map "[v]" -map "[a]" -t 7 -r 24 \
  -c:v libx264 -preset slow -crf 17 -pix_fmt yuv420p \
  -c:a aac -b:a 192k -movflags +faststart "$OUT"
