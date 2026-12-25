ffmpeg -version | head -1; lsb_release -d; fc-match 'Sans:bold'
printf Zanebot > /tmp/x.txt
D="drawtext=textfile='/tmp/x.txt':font='Sans:bold':fontsize=150:fontcolor=0x00f5ff:x=(w-tw)/2:y=(h-th)/2"
t() { echo "--- $1"; ffmpeg -hide_banner -v info -y -filter_complex "$2" -frames:v 1 -c:v mjpeg -q:v 2 -f image2pipe pipe:1 2>&1 >/tmp/o.jpg | grep -iE "error|invalid|cannot|fail|not " | head -6; stat -c %s /tmp/o.jpg; }
t plain "color=c=black:s=1024x512:d=1,format=rgba,$D,format=yuvj420p"
t border "color=c=black:s=1024x512:d=1,format=rgba,$D:borderw=4:bordercolor=0xffffff:shadowx=6:shadowy=6:shadowcolor=black@0.6,format=yuvj420p"
t gbrp "color=c=black:s=1024x512:d=1,format=gbrp,$D,gblur=sigma=22,format=yuvj420p"
t fontfile "color=c=black:s=1024x512:d=1,format=rgba,drawtext=textfile='/tmp/x.txt':fontfile=$(fc-match -f '%{file}' 'Sans:bold'):fontsize=150,format=yuvj420p"
t blend "color=c=black:s=1024x512:d=1,format=gbrp[a];color=c=red:s=1024x512:d=1,format=gbrp[b];[b][a]blend=all_mode=screen,format=yuvj420p"
t yuv420 "color=c=black:s=1024x512:d=1,format=rgba,format=yuv420p"
