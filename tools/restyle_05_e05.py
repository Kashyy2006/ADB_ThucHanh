"""Rebuild report 05 with the page system and prose patterns measured in E05.pdf."""
from pathlib import Path
import ast, copy, hashlib, json, re, sys, uuid, zipfile
from lxml import etree
from docx import Document
from docx.shared import Pt
from docx.enum.text import WD_ALIGN_PARAGRAPH
from docx.enum.table import WD_TABLE_ALIGNMENT, WD_CELL_VERTICAL_ALIGNMENT
from docx.oxml import OxmlElement
from docx.oxml.ns import qn
from PIL import Image, ImageDraw, ImageFont

ROOT=Path(__file__).resolve().parents[1]
TMP=ROOT/'tmp/e05_restyle';TMP.mkdir(parents=True,exist_ok=True)
ASSETS=ROOT/'tools/assets'; FONT=ASSETS/'lora'
OUTPUT=ROOT/'docs/05_Phan_tich_giao_tac_TV2.docx'
DATA=ASSETS/'05_content.json'
if not DATA.exists() or '--refresh-source' in sys.argv:
 original=Document(OUTPUT)
 source={'paragraphs':[p.text for p in original.paragraphs],
         'tables':[[[c.text for c in row.cells] for row in t.rows] for t in original.tables]}
 DATA.write_text(json.dumps(source,ensure_ascii=False,indent=2),encoding='utf8')
source=json.loads(DATA.read_text(encoding='utf8'));paras=source['paragraphs'];tabs=source['tables']

def make_fonts():
 if (FONT/'Lora-Regular.ttf').exists():return
 sys.path.insert(0,str(TMP/'deps'))
 from fontTools.ttLib import TTFont
 from fontTools.varLib.instancer import instantiateVariableFont
 for italic in [False,True]:
  variable=FONT/('Lora-Italic-Variable.ttf' if italic else 'Lora-Variable.ttf')
  for weight in [400,700]:
   style=('Bold' if weight==700 else '')+('Italic' if italic else '') or 'Regular'
   f=instantiateVariableFont(TTFont(variable),{'wght':weight},inplace=False)
   for platform,enc,lang in [(3,1,0x409),(1,0,0)]:
    for key,value in [(1,'Lora'),(2,style),(4,'Lora '+style),(6,'Lora-'+style),(16,'Lora'),(17,style)]:
     f['name'].setName(value,key,platform,enc,lang)
   f['head'].macStyle=(1 if weight==700 else 0)+(2 if italic else 0)
   f['OS/2'].fsSelection=(32 if weight==700 else 0)+(1 if italic else 0)+(64 if style=='Regular' else 0)
   f.save(FONT/f'Lora-{style}.ttf')
make_fonts()

contract=f'''# E05 presentation contract
Reference: E05/E05.pdf, SHA256 {hashlib.sha256((ROOT/'E05/E05.pdf').read_bytes()).hexdigest()}.
36 pages, measured PDF page box 596 x 842 pt; content left 72 pt, right 524 pt.
Typeface Lora (regular/bold/italic), black. Body 12 pt at 15.36 pt baseline interval;
dense analysis 11 pt at 14.08 pt baseline interval. Left aligned, zero paragraph gap.
Title centered 26 pt bold; subtitle centered 18 pt regular. Main sections 20 pt bold,
subsections 14 pt bold; numbered hierarchy 1., 3.1., etc. No running header/footer/page number.
Table headers white, bold, centered; black thin grid; body 11-12 pt, dense matrices 9.5-10 pt.
Narrative workflow: actor, input, numbered steps, exception, outcome, estimated frequency.
Analysis follows the source RB pattern: + bold field label then inline prose.
Content slots: preserve eight T01-T08, source assumptions, R/I/U/D matrix, three diagrams,
all measured tables, EXPLAIN/SQL Server distinction, limitations and source paths.
Reference is PDF, so there is no reference DOCX package to clone. Reconstruct native DOCX
styles from the PDF measurements. Font files downloaded from google/fonts under OFL;
embed all four static Lora faces in DOCX so installed Times New Roman is never a fallback.
Only report 05 and its generation path change. Reference PDF, SQL, report 04 and raw results stay unchanged.
'''
(TMP/'artifact.md').write_text(contract,encoding='utf8')

doc=Document();sec=doc.sections[0]
sec.page_width=Pt(596);sec.page_height=Pt(842)
sec.top_margin=sec.bottom_margin=sec.left_margin=sec.right_margin=Pt(72)
sec.header_distance=sec.footer_distance=Pt(36)
sec.different_first_page_header_footer=False
for x in doc.settings.element.findall(qn('w:evenAndOddHeaders')):doc.settings.element.remove(x)
for hf in [sec.header,sec.footer,sec.first_page_header,sec.first_page_footer,sec.even_page_header,sec.even_page_footer]:
 for p in hf.paragraphs:p.clear()

def face(run,size=12,bold=None,italic=None):
 run.font.name='Lora';run.font.size=Pt(size)
 if bold is not None:run.bold=bold
 if italic is not None:run.italic=italic
 rp=run._r.get_or_add_rPr();rf=rp.find(qn('w:rFonts'))
 if rf is None:rf=OxmlElement('w:rFonts');rp.insert(0,rf)
 for k in list(rf.attrib):
  if 'theme' in k.lower():del rf.attrib[k]
 for key in ['ascii','hAnsi','eastAsia','cs']:rf.set(qn('w:'+key),'Lora')
 rf.set(qn('w:hint'),'default')
 lang=rp.find(qn('w:lang'))
 if lang is None:lang=OxmlElement('w:lang');rp.append(lang)
 for key in ['val','eastAsia','bidi']:lang.set(qn('w:'+key),'vi-VN')
 sizecs=rp.find(qn('w:szCs'))
 if sizecs is None:sizecs=OxmlElement('w:szCs');rp.append(sizecs)
 sizecs.set(qn('w:val'),str(round(size*2)))
 if bold is not None:
  bcs=rp.find(qn('w:bCs'))
  if bcs is None:bcs=OxmlElement('w:bCs');rp.append(bcs)
  bcs.set(qn('w:val'),'1' if bold else '0')
def fmt(p,size=12,line=None,before=0,after=0,keep=False):
 f=p.paragraph_format;f.space_before=Pt(before);f.space_after=Pt(after)
 f.line_spacing=Pt(line or size*1.28);f.keep_with_next=keep;f.widow_control=True
 for r in p.runs:face(r,size)
 return p
for name,size,line in [('Normal',12,15.36),('Title',26,35),('Subtitle',18,25),('Heading 1',20,27),('Heading 2',14,19),('Heading 3',12,16),('Caption',11,14.08)]:
 st=doc.styles[name];st.font.name='Lora';st.font.size=Pt(size);st.font.color.rgb=__import__('docx').shared.RGBColor(0,0,0)
 st.font.bold=name in ['Title','Heading 1','Heading 2','Heading 3']
 st.font.italic=False;st.paragraph_format.space_before=Pt(0);st.paragraph_format.space_after=Pt(0);st.paragraph_format.line_spacing=Pt(line)
 for el in st.element.xpath('./w:pPr/w:pBdr'):el.getparent().remove(el)
 rf=st.element.get_or_add_rPr().find(qn('w:rFonts'))
 for k in list(rf.attrib):
  if 'theme' in k.lower():del rf.attrib[k]
 for key in ['ascii','hAnsi','eastAsia','cs']:rf.set(qn('w:'+key),'Lora')
 for el in st.element.xpath('./w:rPr/w:spacing'):el.getparent().remove(el)
doc.core_properties.title='Báo cáo phân tích giao tác - FitLife Hub'
doc.core_properties.author='Nhóm 02 - TV2'
doc.core_properties.subject='Nhiệm vụ 5 - Kịch bản và phân tích truy vấn'

def p(text='',size=12,before=0,after=0):return fmt(doc.add_paragraph(text),size,before=before,after=after)
def h(text,level=1,before=None):
 pa=doc.add_paragraph(text,'Heading '+str(level));return fmt(pa,{1:20,2:14,3:12}[level],line={1:27,2:19,3:16}[level],before=(4 if level==1 else 2) if before is None else before,keep=True)
def labeled(label,text='',size=12,plus=False):
 pa=doc.add_paragraph();fmt(pa,size)
 if plus:
  pa.paragraph_format.left_indent=Pt(18);pa.paragraph_format.first_line_indent=Pt(-18)
  face(pa.add_run('+   '),size)
 face(pa.add_run(label+': '),size,True);face(pa.add_run(text),size,False)
 return pa
def number_list(items):
 # Native Word numbering, restarted for each workflow.
 numbering=doc.part.numbering_part.element
 aid=max([int(x.get(qn('w:abstractNumId'))) for x in numbering.findall(qn('w:abstractNum'))]+[-1])+1
 nid=max([int(x.get(qn('w:numId'))) for x in numbering.findall(qn('w:num'))]+[0])+1
 abstract=OxmlElement('w:abstractNum');abstract.set(qn('w:abstractNumId'),str(aid))
 nsid=OxmlElement('w:nsid');nsid.set(qn('w:val'),f'{aid+13702001:08X}');abstract.append(nsid)
 mt=OxmlElement('w:multiLevelType');mt.set(qn('w:val'),'singleLevel');abstract.append(mt)
 lvl=OxmlElement('w:lvl');lvl.set(qn('w:ilvl'),'0')
 for tag,value in [('start','1'),('numFmt','decimal'),('lvlText','%1.'),('lvlJc','left')]:
  el=OxmlElement('w:'+tag);el.set(qn('w:val'),value);lvl.append(el)
 pp=OxmlElement('w:pPr');ind=OxmlElement('w:ind');ind.set(qn('w:left'),'720');ind.set(qn('w:hanging'),'360');pp.append(ind);lvl.append(pp)
 abstract.append(lvl)
 # OOXML requires all abstractNum definitions before the concrete num elements.
 first_num=numbering.find(qn('w:num'))
 if first_num is None:numbering.append(abstract)
 else:numbering.insert(list(numbering).index(first_num),abstract)
 num=OxmlElement('w:num');num.set(qn('w:numId'),str(nid));ref=OxmlElement('w:abstractNumId');ref.set(qn('w:val'),str(aid));num.append(ref)
 over=OxmlElement('w:lvlOverride');over.set(qn('w:ilvl'),'0');start=OxmlElement('w:startOverride');start.set(qn('w:val'),'1');over.append(start);num.append(over);numbering.append(num)
 for item in items:
  pa=p(item);pr=pa._p.get_or_add_pPr();np=OxmlElement('w:numPr');il=OxmlElement('w:ilvl');il.set(qn('w:val'),'0');ni=OxmlElement('w:numId');ni.set(qn('w:val'),str(nid));np.extend([il,ni]);pr.append(np)
def table(rows,widths,size=11,centers=()):
 t=doc.add_table(rows=0,cols=len(rows[0]));t.autofit=False;t.alignment=WD_TABLE_ALIGNMENT.LEFT
 for i,width in enumerate(widths):t.columns[i].width=Pt(width)
 for ri,row in enumerate(rows):
  cells=t.add_row().cells
  for ci,text in enumerate(row):
   c=cells[ci];c.width=Pt(widths[ci]);c.vertical_alignment=WD_CELL_VERTICAL_ALIGNMENT.CENTER
   cp=c._tc.get_or_add_tcPr();b=OxmlElement('w:tcBorders')
   for edge in ['top','left','bottom','right']:
    e=OxmlElement('w:'+edge);e.set(qn('w:val'),'single');e.set(qn('w:sz'),'5');e.set(qn('w:color'),'000000');b.append(e)
   cp.append(b);m=OxmlElement('w:tcMar')
   for edge,value in [('top',55),('bottom',55),('left',80),('right',80)]:
    e=OxmlElement('w:'+edge);e.set(qn('w:w'),str(value));e.set(qn('w:type'),'dxa');m.append(e)
   cp.append(m)
   pa=c.paragraphs[0];pa.text=text;fmt(pa,size)
   if ri==0 or ci in centers:pa.alignment=WD_ALIGN_PARAGRAPH.CENTER
   for r in pa.runs:face(r,size,ri==0)
  pr=t.rows[-1]._tr.get_or_add_trPr();pr.append(OxmlElement('w:cantSplit'))
  if ri==0:
   pr.append(OxmlElement('w:tblHeader'))
  if ri==0 or (len(rows)<=10 and ri<len(rows)-1):
   for c in cells:
    for pa in c.paragraphs:pa.paragraph_format.keep_with_next=True
 return t

# Redraw existing technical diagrams with the reference font and black outlines.
syntax=ast.parse((ROOT/'tools/build_docs.py').read_text(encoding='utf8'))
values={}
for node in syntax.body:
 if isinstance(node,ast.Assign) and len(node.targets)==1 and isinstance(node.targets[0],ast.Name):
  try:values[node.targets[0].id]=ast.literal_eval(node.value)
  except (ValueError,TypeError):pass
def font(n,bold=False):return ImageFont.truetype(str(FONT/('Lora-Bold.ttf' if bold else 'Lora-Regular.ttf')),n)
def box(draw,xy,text,size=28):
 text=text.replace('→',' > ').replace('↔',' <-> ')
 draw.rectangle(xy,fill='white',outline='black',width=2)
 lines=[];f=font(size)
 for line in text.split('\n'):
  s=''
  for w in line.split():
   v=(s+' '+w).strip()
   if draw.textbbox((0,0),v,font=f)[2]>xy[2]-xy[0]-24 and s:lines.append(s);s=w
   else:s=v
  lines.append(s)
 y=(xy[1]+xy[3]-len(lines)*(size+8))/2
 for s in lines:
  draw.text(((xy[0]+xy[2]-draw.textbbox((0,0),s,font=f)[2])/2,y),s,font=f,fill='black');y+=size+8
def arrow(draw,a,b):
 import math
 draw.line([a,b],fill='black',width=3);theta=math.atan2(b[1]-a[1],b[0]-a[0]);l=13
 draw.polygon([b,(b[0]-l*math.cos(theta-.45),b[1]-l*math.sin(theta-.45)),(b[0]-l*math.cos(theta+.45),b[1]-l*math.sin(theta+.45))],fill='black')
images=TMP/'diagrams';images.mkdir(exist_ok=True)
im=Image.new('RGB',(1600,1470),'white');draw=ImageDraw.Draw(im)
for rect,text in values['nodes'].values():box(draw,rect,text)
for a,b in [((800,205),(800,265)),((560,315),(460,315)),((260,365),(260,465)),((260,585),(260,680)),((260,800),(260,895)),((800,365),(800,465)),((800,585),(800,680)),((800,800),(800,895)),((800,1015),(800,1135)),((460,970),(520,970)),((520,970),(520,525)),((520,525),(560,525))]:arrow(draw,a,b)
draw.text((1060,830),'Nhánh tự do: T01 > T06',font=font(23),fill='black')
draw.text((40,1330),'T01 có thể chuyển sang T03 để mua thêm gói. T08 là nhánh báo cáo độc lập.',font=font(27),fill='black')
draw.text((40,1380),'Mỗi T là một transaction DB riêng, không giữ khóa khi chờ cổng thanh toán.',font=font(27),fill='black')
im.save(images/'pathway.png')
im=Image.new('RGB',(1600,1650),'white');draw=ImageDraw.Draw(im)
for i,(tid,steps) in enumerate(values['paths']):
 y=100+i*175;draw.text((20,y+48),tid,font=font(32,True),fill='black')
 for j,step in enumerate(steps):
  x=140+j*360;box(draw,(x,y,x+315,y+125),step,27)
  if j<3:arrow(draw,(x+315,y+62),(x+360,y+62))
draw.text((35,1540),'Mọi T ghi: BEGIN TRAN và khóa writer trước bước đầu; lỗi: ROLLBACK + THROW.',font=font(27),fill='black')
draw.text((35,1590),'* Qua trigger. Thứ tự logic; optimizer có thể đổi thứ tự JOIN trong một statement.',font=font(27),fill='black')
im.save(images/'data_paths.png')
im=Image.new('RGB',(1600,1450),'white');draw=ImageDraw.Draw(im)
for j,(label,detail) in enumerate(values['groups']):box(draw,(650,100+j*235,1535,260+j*235),label+'\n'+detail,28)
for i,(tid,name,_,freq,_) in enumerate(values['tx']):
 y=120+i*145;box(draw,(35,y,455,y+100),f'{tid} {name}\n{freq} lần/ngày',25)
 for g in values['use'][tid]:arrow(draw,(455,y+50),(650,150+g*235+i*7))
draw.text((40,1305),'Bao gồm truy cập qua view, function và trigger; mũi tên không biểu diễn luồng điều khiển.',font=font(26),fill='black')
draw.text((40,1355),'Chi tiết R/I/U/D và các bảng không tham gia được trình bày trong ma trận tham chiếu.',font=font(27),fill='black')
im.save(images/'usage.png')

title=doc.add_paragraph('Báo cáo phân tích giao tác','Title');title.alignment=WD_ALIGN_PARAGRAPH.CENTER
sub=doc.add_paragraph('Đồ án thực hành CSDLNC - Nhóm 02','Subtitle');sub.alignment=WD_ALIGN_PARAGRAPH.CENTER
h('1. Tổng quan và phạm vi phân tích',before=0)
p(paras[1])
p(paras[4])
p(paras[5])
h('2. Các giả định phân tích')
p('Các tần suất dùng để phân tích tải là số ước tính của toàn hệ thống trong E05. Những điểm chưa được quy định hoặc chưa được đo được ghi riêng thành giả định dưới đây.')
table([['Mã','Nội dung giả định'],
 ['AS-PT01','T01 dùng 90 lượt tra cứu lịch sử hội viên/ngày trong QT-10 làm đại diện cho tra cứu hồ sơ và quyền gói.'],
 ['AS-PT02','Mỗi lượt mua gói hoặc mua sản phẩm tạo một hóa đơn và một lần thu thành công. T03 và T04 cùng có 70 + 100 = 170 lượt/ngày; callback retry là tải bổ sung chưa ước lượng.'],
 ['AS-PT03','Baseline dùng SMALL, seed 20602. T04 đo nhánh mua gói; T06 đo nhánh tập tự do. MEDIUM/LARGE, nhánh bán sản phẩm và check-in PT chưa được đo hiệu năng ở lần bàn giao này.']], [55,397],11)
h('3. Mô tả chi tiết các giao tác')
p('Mỗi giao tác gồm tác nhân, đầu vào, các bước thực hiện, ngoại lệ, kết quả và tần suất ước tính, theo cách mô tả quy trình trong E05. Phần phân tích kèm theo nêu điều kiện tìm kiếm, JOIN, dữ liệu đọc/ghi, độ chọn lọc và chi phí dự kiến.')
table(tabs[0],[35,190,77,150],11,centers=(0,2))
actors=['Nhân viên tra cứu hồ sơ; hội viên xem thông tin của mình.','Hội viên và nhân viên tiếp nhận hồ sơ.','Hội viên và nhân viên lập hóa đơn.','Nhân viên xác nhận thu hoặc dịch vụ thanh toán đã được ứng dụng xác minh.','Hội viên, nhân viên hỗ trợ đặt lịch và huấn luyện viên.','Hội viên, thiết bị đọc thẻ/QR và nhân viên hỗ trợ.','Hội viên, thiết bị đọc thẻ/QR và nhân viên hỗ trợ.','Quản lý hoặc nhân viên có quyền xem báo cáo doanh thu.']
inputs=['CCCD của hội viên và mốc thời gian tra cứu quyền sử dụng.','Mã hội viên, CCCD, họ tên, số điện thoại, ngày sinh, ngày đăng ký; email và giới tính nếu có.','Mã hóa đơn, hội viên, chi nhánh, nhân viên lập, thời điểm lập; các dòng gói/sản phẩm dạng JSON và giảm giá.','Mã hóa đơn, mã giao dịch, hình thức, số tiền, thời điểm xác nhận và mã tham chiếu nếu có.','Mã lịch, hội viên, gói PT đã mua, HLV, chi nhánh, thời điểm bắt đầu/kết thúc.','Mã lượt, hội viên, chi nhánh, giờ vào, thiết bị; đúng một mã gói tập tự do hoặc mã lịch PT.','Mã lượt check-in, hội viên, chi nhánh và giờ ra.','Chi nhánh, thời điểm bắt đầu và kết thúc kỳ báo cáo.']
steps=[
 ['Tìm hồ sơ theo CCCD để xác định đúng hội viên.','Tra các gói đã thanh toán còn hiệu lực tại mốc thời gian yêu cầu; tổng hợp lịch PT và lượt sử dụng để tính quyền còn lại.','Trả hồ sơ và danh sách gói thành hai tập kết quả; gói còn hiệu lực nhưng hết lượt vẫn hiển thị số lượt còn bằng 0.'],
 ['Kiểm tra các trường bắt buộc, CCCD 12 chữ số và ngày sinh không sau ngày đăng ký.','Đối chiếu mã hội viên và CCCD trong transaction. Nếu là yêu cầu gửi lại có thông tin khớp thì trả kết quả đã có.','Thêm hồ sơ mới; trigger tự mở kỳ hạng Silver. Chỉ trả thành công sau khi transaction hoàn tất.'],
 ['Đọc các dòng JSON, kiểm tra mỗi dòng chọn đúng một gói hoặc một sản phẩm và số lượng nguyên dương.','Lấy đơn giá từ danh mục của database; kiểm tra mặt hàng được cung cấp hoặc kinh doanh tại chi nhánh.','Thêm hóa đơn Chờ thanh toán và các dòng chi tiết trong cùng transaction. Chưa cấp gói, trừ kho hoặc cộng điểm.'],
 ['Khóa hóa đơn và đối chiếu mã giao dịch với xác nhận khoản thu đã được ứng dụng kiểm tra.','Phân bổ giảm giá cho các dòng, ghi hoặc xác nhận giao dịch thành công; số tiền phải khớp tiền thực trả.','Chuyển hóa đơn sang Đã thanh toán. Trigger cấp gói, xuất sản phẩm, cộng điểm và xét hạng trong cùng transaction.','Nếu nhận lại cùng xác nhận thì trả kết quả đã chốt, không thực hiện tác động lần hai.'],
 ['Kiểm tra gói PT thuộc hội viên, còn hiệu lực, còn buổi và chi nhánh đang cung cấp dịch vụ.','Đối chiếu lịch chưa hủy để HLV và hội viên không trùng giờ. Toàn bộ buổi phải nằm trong giờ phục vụ và hạn gói.','Ghi lịch Đã đặt, giữ một buổi theo AS-02 của E05. Không ghi thêm dòng sử dụng dịch vụ cho chính buổi PT.'],
 ['Tra lượt hiện diện đang mở của hội viên trên toàn hệ thống. Nếu đã có thì chuyển đối soát, không tạo lượt mới.','Kiểm tra gói tập tự do hoặc lịch PT hợp lệ tại chi nhánh và thời điểm quét. Với PT, dùng buổi đã giữ cho lịch.','Ghi LUOT_CHECK_IN và đúng một dòng CHECK_IN_TU_DO hoặc CHECK_IN_PT trong cùng transaction. Chỉ thông báo vào tập sau khi lưu đủ.'],
 ['Tìm và khóa đúng lượt theo mã check-in, hội viên và chi nhánh.','Kiểm tra giờ ra không sớm hơn giờ vào; nếu đã đóng thì yêu cầu gửi lại phải giữ nguyên giờ ra.','Ghi giờ ra cho lượt đang mở và kết thúc transaction. Không đóng nhầm lượt mới nếu yêu cầu cũ được gửi lại.'],
 ['Kiểm tra quyền xem dữ liệu, chi nhánh và khoảng thời gian Từ nhỏ hơn Đến.','Lọc các hóa đơn đã thanh toán theo chi nhánh và thời điểm thanh toán trong khoảng [Từ, Đến).','Tính tiền thực trả từ chi tiết hóa đơn và giảm giá; tổng hợp số hóa đơn và doanh thu theo chi nhánh. Không JOIN các lần thử thanh toán để tránh nhân bản doanh thu.']]
exceptions=['Không có CCCD hoặc mốc thời gian thì từ chối. Không tìm thấy dữ liệu thì trả tập kết quả rỗng, không tự tạo hoặc gộp hồ sơ.','Thiếu/sai dữ liệu, CCCD đã dùng hoặc mã cũ có thông tin khác thì từ chối và rollback.','JSON rỗng/sai, mặt hàng không được bán, số lượng không hợp lệ hoặc giảm giá không nhỏ hơn tổng tiền thì từ chối. Schema hiện tại chỉ hỗ trợ hóa đơn có thực trả dương.','Hóa đơn không tồn tại/đã hủy, số tiền sai, thông tin xác nhận khác hoặc không đủ tồn thì rollback toàn bộ; khoản thu không được để lại ở trạng thái thành công.','Gói sai chủ, ngoài hạn, hết buổi, lịch trùng giờ, HLV không hợp lệ hoặc ngoài giờ mở cửa thì từ chối.','Gói/lịch không hợp lệ, hội viên có lượt mở, sai nguồn quyền hoặc thiếu thiết bị thì từ chối và rollback.','Không tìm thấy lượt phù hợp, giờ ra sớm hơn giờ vào hoặc yêu cầu lặp có giờ ra khác thì từ chối.','Bộ lọc không hợp lệ thì từ chối. Không có hóa đơn phù hợp thì trả tập kết quả rỗng.']
outcomes=['Hồ sơ và quyền sử dụng được hiển thị theo mốc thời gian đã chọn.','Có một hồ sơ và một kỳ hạng Silver đầu tiên; không tạo trùng khi gửi lại yêu cầu.','Hóa đơn chờ và toàn bộ chi tiết được ghi nhận nguyên tử.','Khoản thu, trạng thái hóa đơn và quyền lợi nhất quán; tác động chỉ xảy ra một lần.','Lịch được giữ đúng một buổi; không tranh cùng buổi cuối khi hai request đồng thời.','Một lượt hiện diện có đầy đủ đúng một chi tiết quyền vào tập.','Đúng lượt hiện diện được đóng; không phát sinh thay đổi số buổi/lượt.','Doanh thu VND và số hóa đơn, mỗi hóa đơn được tính một lần.']
for i,(tid,name,proc,freq,context) in enumerate(values['tx']):
 h(f'3.{i+1}. {tid} - {name}',2)
 labeled('Tác nhân',actors[i]);labeled('Đầu vào',inputs[i]);labeled('Các bước thực hiện')
 number_list(steps[i]);labeled('Ngoại lệ',exceptions[i]);labeled('Kết quả',outcomes[i]);labeled('Tần suất ước tính',tabs[3+i][1][1])
 labeled('SQL tương ứng',f'05_queries.sql, khối {tid}; gọi dbo.{proc}. Phần xử lý và kiểu tham số được định nghĩa trong 04_procedures.sql.',11)
 form=tabs[3+i]
 for row,label in [(2,'Điều kiện tìm kiếm'),(3,'Bảng truy cập và JOIN'),(4,'Dữ liệu đọc/ghi'),(5,'Độ chọn lọc'),(6,'Chi phí dự kiến')]:labeled(label,form[row][1],11,True)
 if tid=='T03':p('Lưu ý: Chỉ trạng thái Chờ thanh toán được tạo ở T03; nhánh chốt thu của trigger hóa đơn không chạy. Quyền lợi phát sinh tại T04.',11)
p(paras[31],11,before=4)

h('4. Sơ đồ giao tác')
for title,file,caption in [('4.1. Transaction Pathway Diagram','pathway.png',paras[9]),('4.2. Đường truy cập dữ liệu theo giao tác','data_paths.png',paras[13]),('4.3. Transaction Usage Map','usage.png',paras[17])]:
 # Diagrams are separate exhibits, matching the full-page diagram treatment in the source.
 pa=h(title,2)
 if file!='pathway.png':pa.paragraph_format.page_break_before=True
 picture=p();picture.paragraph_format.keep_with_next=True
 picture.paragraph_format.line_spacing=1.0
 picture.add_run().add_picture(str(images/file),width=Pt(452))
 caption=caption.replace('ở ma trận mục 4','ở ma trận mục 5')
 p(caption,11)

h('5. Ma trận tham chiếu giao tác và bảng')
p(paras[20],11)
for idx,tabid in enumerate([1,2],1):
 h(f'5.{idx}. Ma trận tham chiếu - phần {idx}',2)
 table(tabs[tabid],[76]+[47]*8,9.5,centers=tuple(range(1,9)))
 p(paras[21 if idx==1 else 25],10,before=3,after=3)
p(paras[26],11)
h('6. Thu thập số liệu thực thi ban đầu')
h('6.1. Môi trường và phương pháp đo',2)
for index in [49,50]:p(paras[index],11)
table(tabs[11],[120,332],11)
for index in [51,52]:p(paras[index],11)
h('6.2. Kết quả đo',2)
table(tabs[12],[35,104,72,165,76],10,centers=(0,1,2,3,4))
for index in [55,56,57]:p(paras[index],11)
h('6.3. Cost ước lượng và actual plan',2)
p(paras[63],11)
table(tabs[13],[35,93,144,90,90],10,centers=(0,1,3,4))
p(paras[64],11)
table([['Giao tác','Tệp kế hoạch được đối chiếu']]+[[s.split(': ',1)[0],s.split(': ',1)[1]] for s in paras[65:73]],[70,382],11,centers=(0,))
p(paras[73].replace('ở mục 7','ở mục 6.2'),11)
h('7. Nhận xét và hướng thử nghiệm tiếp theo')
for index in [59,60]:p(paras[index],11)
h('8. Tài liệu và tệp bàn giao')
table([['Tài liệu / tệp','Nội dung sử dụng'],
 ['E05/E05.pdf','Nguồn nghiệp vụ và mẫu trình bày; các QT-02 đến QT-10, AS-01 đến AS-04.'],
 ['05_queries.sql; 04_procedures.sql','Tám khối giao tác, SQL đọc/ghi và logic transaction được ứng dụng demo gọi.'],
 ['results/05_reference_matrix.csv','Ma trận đủ 27 bảng, phân biệt đọc/thêm/sửa/xóa và truy cập qua trigger.'],
 ['results/baseline/measurements.csv','24 lượt đo, logical reads và thời gian workload; log .log và 507 actual plan .sqlplan kèm theo.'],
 ['results/05_plan_summary.csv','StatementText, cost và NodeId của kế hoạch được chọn để đối chiếu.'],
 ['results/04_postcheck.log','Đối chiếu 27 bảng SMALL và sáu nhóm ràng buộc sau khi kiểm thử/đo.']], [194,258],10.5)

doc.save(OUTPUT)

def embed_fonts(path):
 W='http://schemas.openxmlformats.org/wordprocessingml/2006/main';R='http://schemas.openxmlformats.org/officeDocument/2006/relationships'
 REL='http://schemas.openxmlformats.org/package/2006/relationships';CT='http://schemas.openxmlformats.org/package/2006/content-types'
 with zipfile.ZipFile(path) as z:parts={name:z.read(name) for name in z.namelist()}
 ft=etree.fromstring(parts['word/fontTable.xml']);rels=etree.fromstring(parts.get('word/_rels/fontTable.xml.rels',f'<Relationships xmlns="{REL}"/>'.encode()))
 for old in ft.findall(f'{{{W}}}font'):
  if old.get(f'{{{W}}}name')=='Lora':ft.remove(old)
 f=etree.SubElement(ft,f'{{{W}}}font');f.set(f'{{{W}}}name','Lora')
 fam=etree.SubElement(f,f'{{{W}}}family');fam.set(f'{{{W}}}val','roman')
 for style,tag in [('Regular','embedRegular'),('Bold','embedBold'),('Italic','embedItalic'),('BoldItalic','embedBoldItalic')]:
  key=uuid.uuid5(uuid.NAMESPACE_URL,'FitLife.E05.Lora.'+style);raw=bytearray((FONT/f'Lora-{style}.ttf').read_bytes())
  obfuscator=key.bytes[::-1]
  for i in range(32):raw[i]^=obfuscator[i%16]
  name=f'word/fonts/Lora-{style}.odttf';parts[name]=bytes(raw)
  rid='rIdLora'+style;rel=etree.SubElement(rels,f'{{{REL}}}Relationship');rel.set('Id',rid);rel.set('Type',R+'/font');rel.set('Target',f'fonts/Lora-{style}.odttf')
  el=etree.SubElement(f,f'{{{W}}}{tag}');el.set(f'{{{R}}}id',rid);el.set(f'{{{W}}}fontKey','{'+str(key).upper()+'}');el.set(f'{{{W}}}subsetted','false')
 types=etree.fromstring(parts['[Content_Types].xml'])
 if not any(x.get('Extension')=='odttf' for x in types):
  el=etree.SubElement(types,f'{{{CT}}}Default');el.set('Extension','odttf');el.set('ContentType','application/vnd.openxmlformats-officedocument.obfuscatedFont')
 settings=etree.fromstring(parts['word/settings.xml'])
 for tag in ['embedTrueTypeFonts','saveSubsetFonts']:
  old=settings.find(f'{{{W}}}{tag}')
  if old is not None:settings.remove(old)
 el=etree.SubElement(settings,f'{{{W}}}embedTrueTypeFonts')
 for name,xml in [('word/fontTable.xml',ft),('word/_rels/fontTable.xml.rels',rels),('[Content_Types].xml',types),('word/settings.xml',settings)]:parts[name]=etree.tostring(xml,encoding='UTF-8',xml_declaration=True,standalone=True)
 temp=path.with_suffix('.new.docx')
 with zipfile.ZipFile(temp,'w',zipfile.ZIP_DEFLATED) as z:
  for name,data in parts.items():z.writestr(name,data)
 temp.replace(path)
embed_fonts(OUTPUT)
print('Restyled report 05 from measured E05 typography, narrative patterns and table layout; embedded Lora.')
