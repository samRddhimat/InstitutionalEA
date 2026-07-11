import io, sys

#path = sys.argv[1]
path = input("Enter HTML file name ")
html = io.open(path, encoding='utf-16').read()

if 'table-highlight.css' not in html:
    html = html.replace(
        '</head>',
        '    <link rel="stylesheet" type="text/css" href="table-highlight.css">\n  </head>',
        1)

if 'table-highlight.js' not in html:
    html = html.replace(
        '</body>',
        '<script src="table-highlight.js" charset="UTF-8"></script>\n</body>',
        1)

io.open(path, 'w', encoding='utf-16').write(html)
print('tags added to', path)
