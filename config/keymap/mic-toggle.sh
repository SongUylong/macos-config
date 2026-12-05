#!/bin/zsh
# Toggle the microphone between muted (input volume 0) and 100. Bound to F5 in skhdrc.
/usr/bin/osascript -e 'if input volume of (get volume settings) > 0 then
  set volume input volume 0
else
  set volume input volume 100
end if' >/dev/null
