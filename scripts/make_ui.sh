#!/usr/bin/env bash
# Turn the V3 prototype into a library that Apache pages can use.
set -eu
sed -e '/^case \$0 in/d' \
    -e '/^\[\[ -d views \]\]/d' \
    -e "/^build ''\$/d" \
    -e 's/%salerts\.csv/%sexport.cgi/' \
    -e "s/^ *printf '<form action=.*/        live_form \"\$cur\" \"\$((104-i))\"/" \
    -e "s/link index 'Restart demo' \"\$cyan\" ''/logout_form/" \
    -e "/#\$shade'/s|<td></td>|<td width='\$((100-percent))%'></td>|" \
    -e "/height='7'/s|<td></td>|<td width='\$((100-\$2))%'></td>|" \
    prototype/render.sh > scripts/ui.sh
bash -n scripts/ui.sh
printf 'Created scripts/ui.sh\n'
