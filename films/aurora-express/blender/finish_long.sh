#!/usr/bin/env bash
set -euo pipefail
# Long Aurora Express cut, about 34 s, 1920x1080, 24 fps.
# Usage: finish_long.sh [output]
# Run from the folder that holds the hybrid opening and the long/ segments,
# or set HYBRID and LONG.
HYBRID="${HYBRID:-/workspace/aurora-express/hybrid}"
LONG="${LONG:-/workspace/aurora-express/long}"
OUT="${1:-$HYBRID/aurora_express_long.mp4}"
DUR=34.125

# Picture: opening (variant_b, 168 frames), wheels (6 s + 2 s chained),
# sky (6 s + 2 s chained), pass-by (first 5 s, before the duplicate engine),
# departure (6 s). Chained continuations drop their first frame, which repeats
# the previous segment's last frame.
ffmpeg -y -hide_banner -loglevel error \
  -i "$HYBRID/variant_b.mp4" -i "$LONG/shot_wheels.mp4" -i "$LONG/shot_wheels_b.mp4" \
  -i "$LONG/shot_sky.mp4" -i "$LONG/shot_sky_b.mp4" -i "$LONG/shot_pass.mp4" -i "$LONG/shot_depart.mp4" \
  -i "$HYBRID/sfx_chuff.mp3" -i "$HYBRID/sfx_wind.mp3" -i "$HYBRID/sfx_whistle.mp3" \
  -filter_complex "
[0:v:0]trim=end_frame=168,setpts=PTS-STARTPTS,scale=1280:720,setsar=1,fps=24[a];
[1:v:0]trim=end_frame=145,setpts=PTS-STARTPTS,scale=1280:720,setsar=1,fps=24[b];
[2:v:0]trim=start_frame=1:end_frame=49,setpts=PTS-STARTPTS,scale=1280:720,setsar=1,fps=24[c];
[3:v:0]trim=end_frame=145,setpts=PTS-STARTPTS,scale=1280:720,setsar=1,fps=24[e];
[4:v:0]trim=start_frame=1:end_frame=49,setpts=PTS-STARTPTS,scale=1280:720,setsar=1,fps=24[f];
[5:v:0]trim=end_frame=120,setpts=PTS-STARTPTS,scale=1280:720,setsar=1,fps=24[g];
[6:v:0]trim=end_frame=145,setpts=PTS-STARTPTS,scale=1280:720,setsar=1,fps=24[h];
[a][b][c][e][f][g][h]concat=n=7:v=1:a=0,
scale=1920:1080:flags=lanczos,
curves=master='0/0 0.08/0.07 0.20/0.20 0.50/0.49 1/1',
colorbalance=rs=-0.035:gs=-0.005:bs=0.045:rm=-0.025:bm=0.03:rh=0.02:bh=-0.01,
format=gbrp,split=2[base][hi];
[hi]curves=all='0/0 0.55/0 0.8/0.55 1/1',gblur=sigma=28[glow];
[base][glow]blend=all_mode=screen:all_opacity=0.28,
vignette=angle=PI/7,
format=yuv420p,noise=c0s=5:c0f=t+u[v];

[7:a]aresample=48000,aformat=channel_layouts=stereo,atrim=0.3:6.3,asetpts=PTS-STARTPTS,aloop=loop=6:size=288000,atrim=0:34.125,volume=1.8,
volume='if(lt(t,7),1,if(lt(t,15.04),1.25,if(lt(t,23.08),0.9,if(lt(t,28.08),1.2,0.95))))':eval=frame,
apad=whole_dur=${DUR},atrim=0:${DUR}[ch];

[8:a]aresample=48000,aformat=channel_layouts=stereo,atrim=0.5:6.5,asetpts=PTS-STARTPTS,aloop=loop=6:size=288000,atrim=0:34.125,volume=3.0,apad=whole_dur=${DUR},atrim=0:${DUR}[wi];

[9:a]aresample=48000,aformat=channel_layouts=stereo,lowpass=f=2600,aecho=0.8:0.7:220|460:0.25|0.15,asplit=3[q1][q2][q3];
[q1]volume=0.42[qa];
[q2]adelay=22400|22400,volume=0.36[qb];
[q3]adelay=27600|27600,volume=0.40[qc];
[qa][qb][qc]amix=inputs=3:normalize=0:duration=longest,apad=whole_dur=${DUR},atrim=0:${DUR}[wh];

[ch][wi][wh]amix=inputs=3:normalize=0:duration=first,
loudnorm=I=-16:TP=-1.5:LRA=11,
afade=t=in:st=0:d=0.15,afade=t=out:st=33.1:d=1.0,
aresample=48000,apad=whole_dur=${DUR},atrim=0:${DUR}[aud]
" \
  -map "[v]" -map "[aud]" -t ${DUR} -r 24 \
  -c:v libx264 -preset slow -crf 17 -pix_fmt yuv420p \
  -c:a aac -b:a 192k -movflags +faststart "$OUT"
