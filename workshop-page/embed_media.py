"""Insert your uploaded media URLs. This tool never publishes anything."""
from pathlib import Path
import argparse,json,re
from urllib.parse import urlsplit
p=argparse.ArgumentParser();p.add_argument('urls',type=Path);p.add_argument('--workshop-file',type=Path)
a=p.parse_args();root=Path(__file__).resolve().parent
text=(root/'description-media.template.bbcode.txt').read_text(encoding='utf-8')
urls=json.loads(a.urls.read_text(encoding='utf-8'))
for name in set(re.findall(r'\{\{media:([^}]+)\}\}',text)):
 url=urls.get(name,'');parsed=urlsplit(url)
 if parsed.scheme!='https' or not parsed.netloc or any(c.isspace() or c in '[]' for c in url):p.error('Add a direct public HTTPS image URL for '+name)
 text=text.replace('{{media:'+name+'}}',url)
if len(text.encode('utf-8'))>=8000:p.error('Description exceeds the Workshop size budget; shorten the text or media URLs.')
# Keep LF bytes exactly as measured above; Windows text-mode CRLF expansion
# could otherwise make the generated file exceed the checked upload budget.
out=root/'description-with-media.bbcode.txt';out.write_bytes(text.encode('utf-8'))
if a.workshop_file:
 lines=a.workshop_file.read_text(encoding='utf-8').splitlines();lines=[line for line in lines if not line.startswith('description=')]
 pos=next(i for i,line in enumerate(lines) if line.startswith('title='))+1
 lines[pos:pos]=['description='+line for line in text.splitlines()]
 a.workshop_file.write_bytes(('\n'.join(lines)+'\n').encode('utf-8'))
print(out)
