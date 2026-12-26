from pathlib import Path
import re, csv, json, statistics, xml.etree.ElementTree as ET
from collections import defaultdict
from PIL import Image, ImageDraw, ImageFont
from docx import Document
from docx.shared import Inches, Pt, RGBColor
from docx.oxml import OxmlElement
from docx.oxml.ns import qn

ROOT=Path(__file__).resolve().parents[1]
ASSET=ROOT/'docs/diagrams'; ASSET.mkdir(parents=True,exist_ok=True)
TMP=ROOT/'tmp/work'
tables=re.findall(r'CREATE TABLE dbo\.(\w+)',(ROOT/'01_schema.sql').read_text(encoding='utf8'))
objects={}; triggers=defaultdict(list)
s=(ROOT/'02_constraints .sql').read_text(encoding='utf8')
modules=[m.group(1).replace("''","'") for m in re.finditer(r"EXEC sys.sp_executesql N'((?:''|[^'])*)';",s,re.S)]
modules+=re.split(r'(?im)^GO\s*$',(ROOT/'04_procedures.sql').read_text(encoding='utf8'))
for module in modules:
 m=re.search(r'CREATE OR ALTER (PROCEDURE|FUNCTION|VIEW|TRIGGER) dbo\.(\w+)',module,re.I)
 if m:
  kind,name=m.groups(); objects[name]=module
  if kind.upper()=='TRIGGER':
   t=re.search(r'\bON dbo\.(\w+)',module,re.I)
   if t: triggers[t.group(1)].append(name)
def walk(name,indirect=False,seen=None):
 if seen is None: seen=set()
 key=(name,indirect)
 if key in seen:return {}
 seen.add(key);body=objects.get(name,'')
 body=re.sub(r'--[^\n]*','',body)
 access=defaultdict(set)
 aliases={a:t for t,a in re.findall(r'\b(?:FROM|JOIN)\s+dbo\.(\w+)\s+(\w+)',body,re.I)}
 for t in re.findall(r'\b(?:FROM|JOIN)\s+dbo\.(\w+)',body,re.I):
  if t in tables:access[t].add(('R',indirect))
 for op,pattern in [('I',r'\bINSERT\s+(?:INTO\s+)?dbo\.(\w+)'),('U',r'\bUPDATE\s+(?:dbo\.)?(\w+)\s+SET'),('D',r'\bDELETE\s+FROM\s+dbo\.(\w+)')]:
  for t in re.findall(pattern,body,re.I):
   t=aliases.get(t,t)
   if t in tables:
    access[t].add((op,indirect))
    for tr in triggers[t]:
     for tab,ops in walk(tr,True,seen).items():access[tab].update(ops)
 for ref in set(re.findall(r'\bdbo\.(\w+)',body,re.I)):
  if ref in objects and ref!=name:
   for tab,ops in walk(ref,indirect,seen).items():access[tab].update(ops)
 return access
tx=[('T01','Tra cứu hội viên','usp_TV2_TraCuuHoiVien','90', 'QT-02, QT-10'),
('T02','Đăng ký hội viên','usp_TV2_DangKyHoiVien','24','QT-02'),
('T03','Lập hóa đơn','usp_TV2_LapHoaDon','170','QT-03, QT-06, QT-07'),
('T04','Xác nhận thanh toán','usp_TV2_XacNhanThanhToan','170','QT-07, QT-08'),
('T05','Đặt lịch PT','usp_TV2_DatLichPT','120','QT-05'),
('T06','Check-in','usp_TV2_CheckIn','600','QT-04'),
('T07','Check-out','usp_TV2_CheckOut','600','QT-04'),
('T08','Báo cáo doanh thu','usp_TV2_DoanhThu','24','QT-10')]
matrix={tid:walk(proc) for tid,_,proc,_,_ in tx}
# T03 tạo HD chỉ ở trạng thái chờ: nhánh #rb_chot của trigger HD không thể chạy.
# Loại tác động tĩnh của nhánh chốt thu ra khỏi giao tác lập hóa đơn.
matrix['T03']={
 'HOA_DON':{('R',False),('R',True),('I',False)},
 'CHI_TIET_HOA_DON':{('R',False),('R',True),('I',False)},
 'GOI_DICH_VU':{('R',False),('R',True)},
 'CHI_NHANH_DICH_VU':{('R',False)},
 'KINH_DOANH_SAN_PHAM':{('R',False),('R',True)},
 'DICH_VU':{('R',True)}, 'GOI_DA_MUA':{('R',True)},
 'GIAO_DICH_THANH_TOAN':{('R',True)},'GIAO_DICH_DIEM':{('R',True)},
 'HANG_HOI_VIEN':{('R',True)},'LICH_SU_HANG':{('R',True)}}
plan_summary=[]
ns={'s':'http://schemas.microsoft.com/sqlserver/2004/07/showplan'}
for tid,*_ in tx:
 candidates=[]
 for file in (ROOT/'results/baseline').glob(tid+'-run1-plan*.sqlplan'):
  tree=ET.parse(file)
  for stmt in tree.findall('.//s:StmtSimple',ns):
   qp=stmt.find('s:QueryPlan',ns)
   if qp is None:continue
   op=qp.find('s:RelOp',ns)
   if op is None:continue
   counters=op.findall('s:RunTimeInformation/s:RunTimeCountersPerThread',ns)
   if not counters:
    for child in op.findall('.//s:RelOp',ns):
     child_counters=child.findall('s:RunTimeInformation/s:RunTimeCountersPerThread',ns)
     if child_counters:
      op=child;counters=child_counters;break
   candidates.append(dict(Transaction=tid,File=file.name,Statement=stmt.get('StatementText',''),
    Cost=float(stmt.get('StatementSubTreeCost','0')),ObservedOp=op.get('PhysicalOp',''),NodeId=op.get('NodeId',''),
    EstimatedRows=op.get('EstimateRows',''),ActualRows=(sum(float(x.get('ActualRows','0')) for x in counters) if counters else None)))
 if candidates:plan_summary.append(max(candidates,key=lambda x:x['Cost']))
with (ROOT/'results/05_plan_summary.csv').open('w',encoding='utf-8-sig',newline='') as f:
 w=csv.DictWriter(f,fieldnames=list(plan_summary[0]));w.writeheader();w.writerows(plan_summary)
# Các tham chiếu thông qua inline TVF cần được khai triển ở trên; FK không coi là R nghiệp vụ.
def cell(tid,tab):
 ops=matrix[tid].get(tab,set()); out=[]
 for op in 'RIUD':
  levels={i for o,i in ops if o==op}
  if levels:out.append(op+('*' if levels=={True} else ('+' if levels=={False,True} else '')))
 return '/'.join(out) or '-'
with (ROOT/'results/05_reference_matrix.csv').open('w',encoding='utf-8-sig',newline='') as f:
 w=csv.writer(f);w.writerow(['Bang']+[t[0] for t in tx]);w.writerows([[tab]+[cell(t[0],tab) for t in tx] for tab in tables])

# Sơ đồ raster gốc, không dùng ảnh sinh AI cho thông tin kỹ thuật.
font_path='C:/Windows/Fonts/times.ttf'; bold_path='C:/Windows/Fonts/timesbd.ttf'
def font(size,bold=False): return ImageFont.truetype(bold_path if bold else font_path,size)
def wrap(draw,text,f,maxw):
 result=[]
 for line in text.split('\n'):
  words=line.split(); s=''
  for word in words:
   candidate=(s+' '+word).strip()
   if draw.textbbox((0,0),candidate,font=f)[2]>maxw and s: result.append(s);s=word
   else:s=candidate
  result.append(s)
 return result
def box(draw,xy,text,color='#edf2f5',size=27):
 draw.rounded_rectangle(xy,radius=14,fill=color,outline='#617583',width=3)
 x1,y1,x2,y2=xy;f=font(size);lines=wrap(draw,text,f,x2-x1-30)
 y=(y1+y2-len(lines)*(size+6))/2
 for line in lines:
  w=draw.textbbox((0,0),line,font=f)[2];draw.text(((x1+x2-w)/2,y),line,font=f,fill='#182c38');y+=size+6
def arrow(draw,a,b,color='#405866'):
 draw.line([a,b],fill=color,width=4)
 import math
 angle=math.atan2(b[1]-a[1],b[0]-a[0]); L=16
 draw.polygon([b,(b[0]-L*math.cos(angle-.45),b[1]-L*math.sin(angle-.45)),(b[0]-L*math.cos(angle+.45),b[1]-L*math.sin(angle+.45))],fill=color)
im=Image.new('RGB',(1600,1470),'white');d=ImageDraw.Draw(im)
d.text((40,25),'Transaction Pathway Diagram',font=font(45,True),fill='black')
nodes={
'start':((560,110,1040,205),'Hội viên / nhân viên / thiết bị'),
'lookup':((560,265,1040,365),'T01 Tra cứu hồ sơ và quyền gói'),
'reg':((60,265,460,365),'T02 Đăng ký nếu chưa có hồ sơ'),
'inv':((60,465,460,585),'T03 Lập hóa đơn chờ\ngói / sản phẩm'),
'pay':((60,680,460,800),'T04 Xác nhận khoản thu\nđã được ứng dụng xác minh'),
'side':((60,895,460,1050),'Trigger: cấp gói, xuất kho,\ncộng điểm và xét hạng\nCOMMIT hoặc ROLLBACK'),
'book':((560,465,1040,585),'T05 Đặt PT: còn buổi, đúng giờ\nkhông trùng HLV / hội viên'),
'in':((560,680,1040,800),'T06 Check-in\ntự do hoặc PT đã đặt'),
'out':((560,895,1040,1015),'T07 Check-out\nđóng đúng mã lượt'),
'report':((560,1135,1040,1255),'T08 Doanh thu theo chi nhánh\nvà khoảng thanh toán [Từ, Đến)'),
'error':((1150,465,1540,800),'Mọi giao tác ghi\nBEGIN TRAN → kiểm tra\n→ ghi dữ liệu → COMMIT\nLỗi: ROLLBACK + THROW\nRetry giữ nguyên mã yêu cầu')}
for rect,text in nodes.values():box(d,rect,text,size=28)
for a,b in [((800,205),(800,265)),((560,315),(460,315)),((260,365),(260,465)),((260,585),(260,680)),((260,800),(260,895)),((800,365),(800,465)),((800,585),(800,680)),((800,800),(800,895)),((800,1015),(800,1135)),((460,970),(520,970)),((520,970),(520,525)),((520,525),(560,525))]:arrow(d,a,b)
d.text((1060,830),'Nhánh tự do: T01 → T06',font=font(23),fill='black')
d.text((40,1330),'T01 có thể chuyển sang T03 để mua thêm gói. T08 là nhánh báo cáo độc lập.',font=font(28),fill='black')
d.text((40,1380),'Đường đi mô tả nghiệp vụ; mỗi T là một transaction DB riêng, không giữ khoá khi chờ cổng thanh toán.',font=font(25),fill='black')
im.save(ASSET/'transaction_pathway.png')
im=Image.new('RGB',(1600,1450),'white');d=ImageDraw.Draw(im)
d.text((40,25),'Transaction Usage Map',font=font(45,True),fill='black')
groups=[('Hội viên và hạng','HV, HHV, LSH'),('Bán hàng và thanh toán','HD, CT, GD, ĐIỂM, KDS, TỒN'),('Quyền sử dụng','GM, GÓI, DV, CN-DV'),('PT và nhân sự','PT, NV, CÔNG TÁC, LƯƠNG'),('Hiện diện và đánh giá','CI, CI-TD, CI-PT, ĐG')]
for j,(label,detail) in enumerate(groups):box(d,(650,130+j*235,1535,290+j*235),label+'\n'+detail,size=29)
use={'T01':[0,1,2,3,4],'T02':[0,1],'T03':[0,1,2],'T04':[0,1,2,3,4],'T05':[1,2,3,4],'T06':[1,2,3,4],'T07':[1,2,3,4],'T08':[1]}
for i,(tid,name,_,freq,_) in enumerate(tx):
 y=150+i*145;box(d,(35,y,455,y+100),f'{tid} {name}\n{freq} lần/ngày',size=26)
 for g in use[tid]:
  end=(650,180+g*235+i*7);arrow(d,(455,y+50),end,'#a9b6bf')
d.text((40,1335),'Bao gồm đọc gián tiếp từ view, function và trigger. Mũi tên là truy cập, không phải luồng điều khiển.',font=font(25),fill='black')
d.text((40,1380),'R/I/U/D chi tiết ở ma trận; các bảng không tham gia được liệt kê riêng để đủ 27 bảng.',font=font(25),fill='black')
im.save(ASSET/'transaction_usage_map.png')
im=Image.new('RGB',(1600,1650),'white');d=ImageDraw.Draw(im)
d.text((35,25),'Transaction Pathways - thứ tự truy cập dữ liệu',font=font(40,True),fill='black')
paths=[
 ('T01',['R HV theo CCCD','R HD → CT → GM\n→ GÓI → DV','R PT, SD, CI-TD\nđếm quyền còn','Trả hồ sơ và gói']),
 ('T02',['R HV: mã / CCCD','I HV','R HHV; I LSH*\nkiểm tra hạng*','COMMIT']),
 ('T03',['JSON; R giá\nGÓI / KDS / CN-DV','I HD chờ','I CT; kiểm tra RB*\nchưa cấp quyền','COMMIT']),
 ('T04',['R + khóa HD\nđối chiếu MaGD','U CT phân bổ\nI/U GD; U HD','I GM, ĐIỂM*\nU TỒN*, I/U LSH*','COMMIT']),
 ('T05',['R GM và quyền\nđúng chủ, còn buổi','R PT: kiểm tra\ntrùng giờ / lượt','R NV, CN-DV*\nI PT + kiểm tra RB*','COMMIT']),
 ('T06',['R CI đang mở','R quyền, CN-DV\nPT nếu tập PT','I CI + I CI-TD\nhoặc I CI-PT','COMMIT']),
 ('T07',['R + khóa CI\nđúng mã / HV / CN','Kiểm tra giờ ra\nU CI.GioRa','R kiểm tra quyền*\nkhông trừ lượt','COMMIT']),
 ('T08',['R HD theo CN,\ntrạng thái, kỳ thu','R CT theo MaHD','SUM thành tiền\ntrừ giảm giá HD','GROUP BY CN\ntrả báo cáo'])]
for i,(tid,steps) in enumerate(paths):
 y=125+i*175;d.text((30,y+48),tid,font=font(32,True),fill='black')
 for j,step in enumerate(steps):
  x=140+j*360;box(d,(x,y,x+315,y+125),step,size=28)
  if j<3:arrow(d,(x+315,y+62),(x+360,y+62))
d.text((35,1550),'Mọi T ghi: BEGIN TRAN + khóa writer trước bước đầu; lỗi tại bất kỳ bước nào → ROLLBACK + THROW.',font=font(26),fill='black')
d.text((35,1600),'* Qua trigger. Sơ đồ là thứ tự logic của SQL; optimizer có thể đổi thứ tự JOIN bên trong một statement.',font=font(25),fill='black')
im.save(ASSET/'transaction_data_pathways.png')

def newdoc(title):
 doc=Document();sec=doc.sections[0];sec.page_width=Inches(8.5);sec.page_height=Inches(11)
 sec.top_margin=sec.bottom_margin=sec.left_margin=sec.right_margin=Inches(1)
 for name in ['Normal','Title','Heading 1','Heading 2','Caption']:
  st=doc.styles[name];st.font.name='Times New Roman';st.font.color.rgb=RGBColor(0,0,0)
  st._element.rPr.rFonts.set(qn('w:eastAsia'),'Times New Roman')
  st.font.size=Pt(12 if name=='Normal' else 18 if name=='Title' else 15 if name=='Heading 1' else 13 if name=='Heading 2' else 10)
  st.paragraph_format.space_after=Pt(6);st.paragraph_format.line_spacing=1.1
  for rf in st._element.xpath('.//w:rFonts'):
   for k in list(rf.attrib):
    if 'theme' in k.lower():del rf.attrib[k]
 for border in doc.styles['Title'].element.xpath('./w:pPr/w:pBdr/w:bottom'):
  border.set(qn('w:val'),'nil')
 for opt in doc.settings.element.findall(qn('w:evenAndOddHeaders')):doc.settings.element.remove(opt)
 sec.different_first_page_header_footer=False
 doc.styles['Heading 1'].paragraph_format.space_before=Pt(12)
 doc.core_properties.title=title;doc.core_properties.author='TV2 - Nhóm 02'
 h=sec.header.paragraphs[0];h.text='FitLife Hub - CSDL nâng cao - Nhóm 02';h.runs[0].font.size=Pt(10)
 foot=sec.footer.paragraphs[0];foot.alignment=1
 foot.add_run('TV2 - ')
 field=OxmlElement('w:fldSimple');field.set(qn('w:instr'),'PAGE');foot._p.append(field)
 doc.add_heading(title,0)
 return doc
def p(doc,s):doc.add_paragraph(s)
def table(doc,headers,rows,widths=None,size=10.5):
 t=doc.add_table(rows=1, cols=len(headers));t.autofit=False
 for i,h in enumerate(headers):t.rows[0].cells[i].text=str(h)
 pr=t.rows[0]._tr.get_or_add_trPr();rep=OxmlElement('w:tblHeader');pr.append(rep)
 for row in rows:
  c=t.add_row().cells
  for i,s in enumerate(row):c[i].text=str(s)
 for ri,row in enumerate(t.rows):
  for ci,c in enumerate(row.cells):
   if widths:c.width=Inches(widths[ci])
   tcPr=c._tc.get_or_add_tcPr();shade=OxmlElement('w:shd');shade.set(qn('w:fill'),'E7E6E6' if ri==0 else 'FFFFFF');tcPr.append(shade)
   borders=OxmlElement('w:tcBorders')
   for edge in ['top','left','bottom','right']:
    el=OxmlElement('w:'+edge);el.set(qn('w:val'),'single');el.set(qn('w:sz'),'4');el.set(qn('w:color'),'D9D9D9');borders.append(el)
   tcPr.append(borders)
   for pa in c.paragraphs:
    pa.paragraph_format.space_after=Pt(3);pa.paragraph_format.space_before=Pt(2);pa.paragraph_format.line_spacing=1.0
    for r in pa.runs:r.font.name='Times New Roman';r.font.size=Pt(size);r.bold=(ri==0)
  # Cấm tách một hàng giữa hai trang.
  pr=row._tr.get_or_add_trPr();pr.append(OxmlElement('w:cantSplit'))
 return t
def page(doc,title):doc.add_page_break();doc.add_heading(title,1)
def code(doc,s):
 for line in s.splitlines():
  pa=doc.add_paragraph();pa.paragraph_format.space_after=Pt(2)
  r=pa.add_run(line);r.font.name='Consolas';r.font.size=Pt(9)

doc=newdoc('Nhiệm vụ 4 - Thủ tục và kiểm thử')
p(doc,'TV2 triển khai các điểm gọi trực tiếp cho ứng dụng demo trên SQL Server, kế thừa quy trình QT-02 đến QT-08 của E05. Mỗi thao tác ghi xác nhận thành công sau khi transaction hoàn tất; lỗi được rollback và trả lại cho ứng dụng bằng THROW.')
doc.add_heading('1. Căn cứ và phạm vi',1)
p(doc,'Nguồn nghiệp vụ: E05/E05.pdf, trang 1-6 (AS-01 đến AS-04, QT-02 đến QT-07), trang 8 (QT-10). Nguồn triển khai: 01_schema.sql, 02_constraints .sql và 03_seed.sql. E05/Order_Entry_Phan_E.sql là ví dụ đo SQL Server: làm ấm, ghi STATISTICS IO/TIME và hoàn tác thử nghiệm; nghiệp vụ Order Entry không được chép sang FitLife.')
p(doc,'Giữ nguyên 27 bảng, toàn bộ trigger và thủ tục TV1. Thêm 9 thủ tục công khai usp_TV2_*, một hàm inline fn_TV2_QuyenGoi và một thủ tục khóa nội bộ. Thủ tục thanh toán, ghi check-in và check-out TV1 được tái sử dụng trong transaction của lớp TV2.')
doc.add_heading('2. Cài đặt và chạy lại',1)
table(doc,['Bước','Thao tác'],[
('1','Tạo database thử mới, SQL Server 2016 SP1+; compatibility level từ 130.'),
('2','Chạy 01_schema.sql, tiếp theo 02_constraints .sql (có khoảng trắng trước .sql).'),
('3','Chạy 03_seed.sql, SMALL, seed 20602; đối chiếu 27 dòng ChenhLech = 0.'),
('4','Chạy 04_procedures.sql. File có CREATE OR ALTER, có thể chạy lại.'),
('5','Chạy tests/04_procedures_tests.sql. Xem results/04_tests.log.'),
('6','Kiểm thử hai phiên bằng tests/04_concurrency.ps1 trên database riêng đã cài đủ 01-04.')],[.65,5.85])
p(doc,'Có thể dùng tools/run_sql.ps1 -CreateDatabase -File 01_schema.sql, rồi gọi runner cho các file tiếp theo. Mặc định server .\\MSSQLSERVER01, database FitLife_TV2_20261208. Runner từ chối tạo đè database đã có và không xóa database.')
page(doc,'3. Giao diện dành cho ứng dụng demo')
table(doc,['Điểm gọi','Đầu vào và kết quả'],[
('usp_TV2_TraCuuHoiVien','CCCD, Luc. Trả hai result set: hồ sơ; các gói đang hiệu lực và số lượt còn. Gói hết lượt vẫn hiện với SoLuotCon = 0.'),
('usp_TV2_DangKyHoiVien','MaHV, CCCD, HoTen, SoDT, NgaySinh, NgayDangKy; Email/GioiTinh tùy chọn. Trả MaHV, KetQua. Trigger mở hạng Silver.'),
('usp_TV2_LapHoaDon','MaHD, MaHV, MaCN, MaNVLap, NgayLap, DongHang JSON, GiamGia. Trả tổng trước giảm và thực trả. DB lấy giá danh mục.'),
('usp_TV2_XacNhanThanhToan','MaHD, MaGD, HinhThuc, SoTien, ThanhToanLuc, MaThamChieu tùy loại. Trả trạng thái và tiền hóa đơn.'),
('usp_TV2_DatLichPT','MaLichPT, MaHV, MaGoiMua, MaNVHLV, MaCN, BatDau, KetThuc. Trả lịch; kiểm tra chủ gói, buổi còn và trùng giờ.'),
('usp_TV2_ChuyenTrangThaiPT','MaLichPT, MaHV, TrangThai = DA_HUY hoặc HOAN_THANH. Trả mã lịch, trạng thái; hoàn thành cần check-in và đã qua giờ kết thúc.'),
('usp_TV2_CheckIn','MaCheckIn, MaHV, MaCN, GioVao, ThietBi; đúng một trong MaGoiMua/MaLichPT. Trả lượt vào.'),
('usp_TV2_CheckOut','MaCheckIn, MaHV, MaCN, GioRa. Trả lượt đã đóng; không thể đóng nhầm lượt mới khi gửi lại yêu cầu cũ.'),
('usp_TV2_DoanhThu','MaCN, Tu, Den. Trả số hóa đơn và tổng VND cho thời điểm thanh toán trong [Tu,Den). Không có dữ liệu: result set rỗng.')],[2.25,4.25],10)
p(doc,'Chữ ký đầy đủ và kiểu dữ liệu nằm cạnh định nghĩa trong 04_procedures.sql. Hàm fn_TV2_QuyenGoi(MaHV, Luc) trả gói, nhóm quyền, hạn và số lượt còn; thủ tục nội bộ usp_TV2_KhoaGhi chỉ chạy trong transaction.')
page(doc,'4. Transaction, đồng thời và xử lý lỗi')
p(doc,'Các thủ tục ghi dùng SET XACT_ABORT ON, SERIALIZABLE, BEGIN TRY/BEGIN TRAN/COMMIT và CATCH: ROLLBACK nếu XACT_STATE() khác 0, sau đó THROW giữ nguyên lỗi. Theo contract sẵn có của TV1, lỗi bên trong có thể rollback toàn bộ transaction ngoài. Backend gọi mỗi nghiệp vụ như một đơn vị độc lập; không ghép các thao tác không liên quan vào transaction ngoài.')
p(doc,'Cổng sp_getapplock độc quyền FitLife_TV2_Write, LockOwner = Transaction, timeout 10 giây được lấy trước khi đọc/ghi. Cổng tuần tự hóa các writer TV2 vì các trigger TV1 rà soát nhiều bảng toàn cục. Ưu điểm là không có hai request demo cùng giữ buổi cuối hay món hàng cuối; chi phí là writer khác cũng phải chờ dù không cùng hội viên. Đây là lựa chọn cho demo, chưa phải thiết kế thông lượng cao.')
p(doc,'Ràng buộc cuối cùng vẫn là PK, UNIQUE CCCD, UX_RB_CheckInMo, UX_RB_ThuThanhCong, khóa dòng/range và trigger TV1. Direct DML hoặc thủ tục TV1 gọi riêng không dùng cổng TV2; khi chạy hỗn hợp vẫn có thể deadlock. Chỉ retry toàn giao tác với lỗi 1205 hoặc 51400, tối đa 3 lần với backoff có jitter và giữ nguyên mã yêu cầu.')
table(doc,['Nhóm','Xử lý'],[
('51402-51406','Hồ sơ, hóa đơn, thông tin thu sai hoặc xung đột mã. Trả thông báo cho người dùng; không tự retry.'),
('51407-51410','Lịch PT sai, hết buổi, trùng giờ hoặc chuyển trạng thái không hợp lệ.'),
('51411-51414','Nguồn check-in sai, lượt đang mở, quyền tập không hợp lệ, hoặc giờ ra sai.'),
('510xx / 26xx / 547','Lỗi nghiệp vụ TV1, trùng khóa hoặc vi phạm FK/CHECK. Giữ nguyên số lỗi để backend phân loại.'),
('Retry thành công','Cùng mã + payload khớp trả lại kết quả, không tạo tác động lần hai. Mã cũ + payload khác bị từ chối.')],[1.25,5.25])
p(doc,'MaHV/MaHD/MaGD/MaLichPT/MaCheckIn do backend cấp bằng cơ chế bảo đảm duy nhất; không lấy MAX+1 tại ứng dụng. Ngày/giờ truyền datetimeoffset với +07:00. Khung PT dùng cận cuối mở, cho phép hai buổi liền nhau.')
page(doc,'5. Bằng chứng kiểm thử chức năng')
p(doc,'Thực thi ngày 08/12/2026 trên SQL Server 2025 17.0.1000.7, database thử riêng. Kết quả 26/26 PASS; không còn hội viên, hóa đơn hoặc giao dịch fixture sau mỗi ca. Chi tiết số lỗi kỳ vọng/thực tế có tại results/04_tests.log; script tái hiện tại tests/04_procedures_tests.sql.')
table(doc,['Nhóm','Ca và tiêu chí đã kiểm tra','Kết quả'],[
('DK01-DK03','Đăng ký/retry chỉ có một kỳ Silver; CCCD trùng; ngày sinh sai.','3 PASS'),
('HD01-HD03','Giá DB và retry không nhân dòng; JSON rỗng; dòng có cả gói/sản phẩm.','3 PASS'),
('TT01-TT04','Thanh toán lặp chỉ cấp gói/cộng điểm một lần; sai tiền; sai payload retry; không đủ tồn phải rollback.','4 PASS'),
('PT01-PT08','Đặt lặp; trùng giờ; ngoài giờ; sai chủ gói; hết 6 buổi; hủy trả buổi; hoàn thành thiếu check-in; hoàn thành lặp không trừ thêm.','8 PASS'),
('CI01-CI04','Check-in/retry; lượt mở ở chi nhánh khác; gói hết hạn; nguồn quyền không độc quyền.','4 PASS'),
('CO01-CO03','Đóng lượt/retry; giờ ra sớm; retry giờ khác.','3 PASS'),
('DT01','Từ chối khoảng báo cáo có Đến không sau Từ.','1 PASS')],[.9,4.7,.9])
p(doc,'Bộ test dùng outer transaction để dựng fixture tạm; ca thành công được ROLLBACK ở harness, ca lỗi được thủ tục rollback toàn bộ. Kịch bản cố ý dùng dữ liệu năm 2025 để phù hợp seed, không lấy ngày hiện tại 2026 làm mốc hiệu lực gói.')
p(doc,'Các ca này xác minh dữ liệu và atomicity, chưa phải kiểm thử tải. Hai giao tác đọc được chạy trong baseline và kiểm tra kế hoạch thực tế. Quyền backend lấy MaHV/chi nhánh từ phiên đã xác thực; không tin các mã do client gửi trực tiếp.')
page(doc,'6. Bằng chứng kiểm thử đồng thời và giới hạn')
p(doc,'Hai kết nối SQL thật: phiên A chạy nghiệp vụ trong outer transaction giữ khóa; phiên B gửi request bất đồng bộ. Harness xác nhận B chưa hoàn tất sau 250 ms, COMMIT A, chờ B rồi kiểm tra bất biến. Sáu ca đều PASS và BWaitingBeforeACommit = True. Fixture được giữ trong FitLife_TV2_Concurrency_20261208, tách khỏi database đo baseline.')
rows=[]
for r in csv.DictReader((ROOT/'results/04_concurrency.csv').open(encoding='utf-8-sig')):
 rows.append((r['Case'],r['SessionBActual'],r['Result']))
table(doc,['Hai request tranh chấp','Lỗi phiên B','Kết quả'],rows,[4.6,1,.9])
p(doc,'CC01: đúng một hồ sơ theo CCCD. CC02: đúng một lượt đang mở. CC03: lịch thứ hai không được tạo. CC04: tổng lịch chưa hủy đúng 6. CC05: cả hai callback thành công nhưng kho chỉ giảm một và có một bản ghi điểm. CC06: kho không âm, hóa đơn thua vẫn chờ, không có khoản thu còn sót.')
doc.add_heading('Giới hạn kế thừa cần biết',2)
p(doc,'01_schema.sql quy định SoTien > 0; mặc dù ghi chú TV1 nói có thể thu 0 đồng, cấu trúc hiện tại không hỗ trợ. TV2 chủ động từ chối hóa đơn thực trả bằng 0; chưa sửa schema ngoài phạm vi nhiệm vụ. Gói thời hạn dùng HetHL NOT NULL theo schema thực tế, dù một số chú thích TV1 nói có gói chỉ theo lượt không hạn.')
p(doc,'LICH_SU_HANG dùng kiểu date trong schema, trong khi thủ tục xét hạng TV1 nhận datetimeoffset. Các phép chuyển hạng nhiều lần trong một ngày có thể cần rà soát thêm ở TV1. Các fixture thanh toán dùng 07:00 +07:00, cùng quy ước 03_seed.sql. Không suy ra bộ test này đã bao phủ mọi tình huống thời gian của TV1.')
p(doc,'Role FitLife_TV2_Demo chỉ được GRANT EXECUTE các điểm gọi công khai. Không tự thêm user, không cấp DML trực tiếp. Backend tin cậy phải xác thực vai trò nhân viên/cổng thu, quyền chi nhánh và chủ hồ sơ trước khi gọi, đặc biệt với xác nhận thanh toán và chuyển trạng thái PT.')
doc.save(ROOT/'docs/04_Thu_tuc_va_kiem_thu_TV2.docx')

doc=newdoc('Nhiệm vụ 5 - Phân tích giao tác')
p(doc,'Phân tích tám giao tác đọc/ghi tiêu biểu của FitLife Hub trên lược đồ 27 bảng hiện có. SQL chạy trực tiếp nằm trong 05_queries.sql; phần xử lý nguyên tử nằm trong 04_procedures.sql. Báo cáo gồm đường đi giao tác, bản đồ sử dụng, ma trận tham chiếu, biểu mẫu phân tích và số đo ban đầu.')
doc.add_heading('1. Lựa chọn và tải nghiệp vụ',1)
table(doc,['Mã','Giao tác','Lần/ngày','Căn cứ'],[(tid,name,freq,src) for tid,name,proc,freq,src in tx],[.5,2.65,.9,2.45])
p(doc,'Nguồn: E05/E05.pdf trang 2-6 và 8. T02, T05-T08 dùng tần suất ước tính tương ứng trong E05. T01 lấy 90 lượt tra cứu lịch sử hội viên/ngày làm đại diện tra cứu hồ sơ và quyền. T03/T04 giả định một hóa đơn và một lần thu thành công cho mỗi 70 lượt mua gói + 100 lượt bán sản phẩm/ngày; callback retry chưa cộng vào tải này. Đây là giả định thiết kế, không phải số quan sát thật.')
p(doc,'T03 chỉ lập hóa đơn chờ; T04 chốt thanh toán và phát sinh quyền lợi. Không giữ transaction mở trong lúc đợi cổng thanh toán. T06 có nhánh tự do/PT; benchmark chọn nhánh tự do. Hủy/hoàn thành lịch có thủ tục và kiểm thử ở nhiệm vụ 4, không được tính thêm thành giao tác thứ chín trong bộ phân tích.')
p(doc,'Theo Thong_ke_so_ban_ghi_FitLife.xlsx, sheet Số bản ghi, SMALL có 4.157 dòng trên 27 bảng. Seed thực đo khớp toàn bộ: HOI_VIEN 120, HOA_DON 240, CHI_TIET_HOA_DON 304, GOI_DA_MUA 184, LICH_PT 120, LUOT_CHECK_IN 840. MEDIUM/LARGE là quy mô dự kiến, chưa đo trong lần bàn giao này.')
page(doc,'2. Transaction Pathway Diagram')
doc.add_picture(str(ASSET/'transaction_pathway.png'),width=Inches(6.5))
p(doc,'Hình 1. Đường đi nghiệp vụ từ nhận diện hội viên tới mua gói, đặt PT, hiện diện và báo cáo. Lỗi tại bất kỳ bước ghi nào làm rollback transaction của chính giao tác đó; việc retry giữ nguyên khóa yêu cầu.')
page(doc,'2.1. Đường truy cập dữ liệu của từng giao tác')
doc.add_picture(str(ASSET/'transaction_data_pathways.png'),width=Inches(6.5))
p(doc,'Hình 1b. Thứ tự kiểm tra, đọc và ghi ở từng giao tác. Bảng viết tắt được giải thích ở ma trận mục 4. Tác động có dấu * do trigger TV1 thực hiện trong cùng transaction; kế hoạch vật lý và thuật toán JOIN thực tế nằm trong các file .sqlplan.')
page(doc,'3. Transaction Usage Map')
doc.add_picture(str(ASSET/'transaction_usage_map.png'),width=Inches(6.5))
p(doc,'Hình 2. Mỗi giao tác liên hệ tới nhóm bảng được truy cập, gồm cả chuỗi gọi view/function/trigger. Một nhánh điều kiện có thể không chạy trong workload baseline. Ma trận sau tách thao tác trực tiếp và tác động trigger.')
abbr={'CHI_NHANH':'CN','SAN_PHAM':'SP','KINH_DOANH_SAN_PHAM':'KDS','SP_CHINH_SACH_HOA_HONG':'HH-SP','TON_KHO':'TỒN','DICH_VU':'DV','CHI_NHANH_DICH_VU':'CN-DV','GOI_DICH_VU':'GÓI','HANG_HOI_VIEN':'HHV','HOI_VIEN':'HV','LICH_SU_HANG':'LSH','NHAN_VIEN':'NV','HOA_DON':'HD','GIAO_DICH_THANH_TOAN':'GD','CHI_TIET_HOA_DON':'CT','GOI_DA_MUA':'GM','SU_DUNG_DICH_VU':'SD','LICH_PT':'PT','LUOT_CHECK_IN':'CI','CHECK_IN_TU_DO':'CI-TD','CHECK_IN_PT':'CI-PT','NHAT_KY_SUA_CHECK_IN':'NK','DANH_GIA_PT':'ĐG','GIAO_DICH_DIEM':'ĐIỂM','NV_CHINH_SACH_HOA_HONG':'HH-NV','LICH_SU_LUONG':'LƯƠNG','LICH_SU_CONG_TAC':'CÔNG TÁC'}
for part,subset in enumerate([tables[:14],tables[14:]],1):
 page(doc,f'4.{part}. Ma trận giao tác × bảng')
 p(doc,'R: đọc; I: thêm; U: sửa; D: xóa. Dấu *: chỉ qua trigger; dấu +: vừa trực tiếp/callee vừa qua trigger; không dấu: SQL của điểm gọi và view/function/callee. Dấu -: không tham chiếu. Ma trận là hợp các nhánh có thể chạy, không phải đếm thao tác ở một execution cụ thể. Không tính đọc FK nội bộ của engine.')
 table(doc,['Bảng']+[t[0] for t in tx],[[abbr[tab]]+[cell(t[0],tab) for t in tx] for tab in subset],[1.3]+[.65]*8,9)
 p(doc,'; '.join(abbr[t]+' = '+t for t in subset)+'.')
 if part==2:
  p(doc,'Không có D vì các nghiệp vụ được chọn giữ lịch sử, hủy bằng đổi trạng thái. U* trên kho/hạng và I* trên gói/điểm là tác động của chốt thu. Ma trận bao gồm cả các truy vấn kiểm tra toàn cục: một bảng chỉ có R* có thể không liên quan trực tiếp tới hội viên đang xử lý nhưng vẫn phát sinh I/O.')

forms=[
('T01','90 lần/ngày; đọc, hồ sơ toàn hệ thống.',
 'CCCD = @CCCD; Luc dùng để lọc ThanhToanLuc ≤ Luc và ngày VN trong [BatDauHL,HetHL).',
 'HV → HD → CT → GM → GÓI → DV; GM → PT, SD, CI-TD để đếm quyền sử dụng.',
 'Đọc hồ sơ, loại gói, hạn và buổi/lượt còn; trả 0 hoặc 1 hồ sơ, nhiều dòng gói; không ghi.',
 'CCCD unique: tối đa 1/120 = 0,833% hồ sơ SMALL. Gói theo MaHV phụ thuộc phân bố.',
 'Ước lượng có seek CCCD; phần đếm số lượt có thể scan bảng con vì thiếu chỉ mục FK. Chi phí O(log HV + các bảng con được quét).'),
('T02','24 lần/ngày; ghi và mở kỳ hạng đầu tiên.',
 'MaHV = @MaHV, CCCD = @CCCD; kiểm tra CCCD 12 chữ số, trường bắt buộc, NgaySinh ≤ NgayDangKy.',
 'Trigger HV tra HHV Silver, ghi LSH; trigger LSH gọi hàm xét hạng từ HV/HD/CT/HHV.',
 'Thêm 1 HV và 1 LSH khi mới; retry khớp không ghi thêm; PK và unique CCCD bảo vệ trùng.',
 'Kiểm tra mã/CCCD tối đa 1 dòng; trigger xét hạng có thể đọc toàn HV/HD/CT dù đầu vào chọn lọc.',
 'Ước lượng thấp ở INSERT gốc, tăng do kiểm tra hạng toàn cục. Có khóa ghi độc quyền; thêm chi phí log và index.'),
('T03','170 lần/ngày, giả định 70 mua gói + 100 mua sản phẩm; ghi.',
 'MaHD = @MaHD; JSON SoDong, MaGoi XOR MaSP, SoLuong > 0; chi nhánh đang bán/cung cấp; giảm giá < tổng.',
 'Dòng JSON LEFT JOIN GÓI, CN-DV, KDS lấy giá; trigger HD/CT gọi kiểm tra tiền, quyền, điểm, hạng.',
 'Thêm 1 HD chờ + k dòng CT; đọc giá và thông tin nhận diện; chưa cấp gói, xuất kho hoặc cộng điểm.',
 'MaHD chọn tối đa 1/240 = 0,417% SMALL; giá theo PK gói hoặc cặp CN/SP. Trigger mở rộng phạm vi.',
 'Dự kiến O(k) tìm giá theo khóa, cộng chi phí kiểm tra toàn cục. JSON parse, ghi k dòng, log và locks là phần thêm.'),
('T04','170 lần/ngày thành công; retry/callback là tải bổ sung chưa ước lượng.',
 'MaHD = @MaHD; MaGD duy nhất; HinhThuc + MaThamChieu; SoTien = tổng dòng - GiamGia; hóa đơn chưa hủy.',
 'HD ↔ CT ↔ GD; trigger liên kết KDS/TỒN, GM/GÓI/DV, ĐIỂM và HV/LSH/HHV.',
 'I/U GD, U CT.GiamGiaPB, U HD; trigger U kho, I gói, I điểm, I/U hạng. Fixture: 2 gói, 1 GD, 1 điểm; không bán SP.',
 'HD một dòng nhưng kiểm tra RB toàn cục. Số gói sinh = tổng SoLuong dòng gói; phân bổ giảm giá theo SoDong.',
 'Chi phí dự kiến cao nhất: trigger nhiều tầng, COUNT/SUM, window phân bổ, sinh gói và cập nhật hạng; thêm log và khóa kho.'),
('T05','120 lần/ngày; ghi lịch và giữ buổi theo AS-02.',
 'MaGoiMua thuộc MaHV, nhóm PT, còn buổi, toàn buổi trong hạn/giờ mở; BatDau < lịch.KetThuc AND lịch.BatDau < KetThuc.',
 'GM → CT → HD lấy chủ; GM → GÓI → DV; PT/NV/CN/CN-DV/CÔNG TÁC; trigger kiểm tra quyền và nhân sự.',
 'I 1 PT.DA_DAT; đọc các lịch chưa hủy cùng HLV hoặc cùng hội viên; không ghi SD, không giảm thêm lượt vật lý.',
 'PK MaGoiMua chọn 1/184 = 0,543% SMALL; điều kiện khoảng thời gian phụ thuộc mật độ HLV/hội viên; OR có thể gây scan.',
 'Có nguy cơ scan/self-join PT toàn cục O(P²) với trigger kiểm tra chồng lấn, dù SQL đặt mới chọn lọc; khóa ghi ngăn tranh buổi cuối.'),
('T06','600 lần/ngày; ghi hiện diện, nhánh tự do hoặc PT.',
 'MaHV có tối đa một CI với GioRa IS NULL; mã gói/lịch khớp chủ, chi nhánh và ngày; chọn đúng một nguồn quyền.',
 'fn quyền đi GM/CT/HD/GÓI/DV và bảng đếm; CI → CI-TD hoặc CI-PT → PT; CN-DV kiểm tra dịch vụ.',
 'I 1 CI + đúng 1 chi tiết CI-TD/CI-PT trong cùng transaction. Check-in PT không ghi SD, không giữ thêm buổi.',
 'CI mở dùng filtered unique index; quyền theo 1 gói. Trigger KiemQuyen vẫn kiểm tra nhiều bảng, không chỉ lượt mới.',
 'Chi phí dự kiến cao do hai INSERT có hai lớp trigger quyền. Nhánh PT có thêm tra lịch; benchmark chỉ đo nhánh tự do.'),
('T07','600 lần/ngày; ghi giờ ra của lượt đã biết.',
 'MaCheckIn + MaHV + MaCN; GioRa ≥ GioVao; nếu lượt đã đóng thì retry phải cùng GioRa.',
 'Tìm CI bằng PK, đối chiếu chủ/CN rồi gọi usp_CheckOut; trigger CI gọi kiểm tra quyền trên các quan hệ liên quan.',
 'U tối đa 1 CI.GioRa. Retry đúng không U lần hai. Không mở lượt khác, không sửa giờ vào.',
 'MaCheckIn chọn tối đa 1/840 = 0,119% SMALL; khóa dòng và unique CI mở. Phạm vi trigger vẫn rộng.',
 'UPDATE gốc rất chọn lọc; phần lớn chi phí dự kiến ở global validation sau UPDATE. Có log và chờ cổng writer.'),
('T08','24 lần/ngày; đọc tổng hợp doanh thu.',
 'MaCN = @MaCN, TrangThaiHD = DA_THANH_TOAN, ThanhToanLuc ≥ Tu AND ThanhToanLuc < Den.',
 'HD JOIN v_RB_TienHoaDon theo MaHD; view CROSS APPLY SUM(CT.SoLuong × DonGia), trừ giảm giá HD một lần.',
 'Đọc số hóa đơn và thực trả, GROUP BY MaCN; không JOIN GD để tránh nhân dòng từ nhiều lần thử thu; không ghi.',
 'CN1 có 40/240 = 16,67% hóa đơn trước lọc trạng thái/thời gian; số sau lọc cần lấy từ actual plan. Không giả định đều 1/12.',
 'Không có index CN/trạng thái/ngày trong baseline nên dự kiến scan HD + gom CT. Ước lượng O(H+D), tùy optimizer chọn JOIN/APPLY.')]
for i in range(0,8,2):
 page(doc,f'5.{i//2+1}. Transaction Analysis Form')
 for tid,freq,search,joins,data,selectivity,cost in forms[i:i+2]:
  name=next(t[1] for t in tx if t[0]==tid);doc.add_heading(tid+' - '+name,2)
  table(doc,['Trường phân tích','Nội dung'],[('Tần suất / loại',freq),('Điều kiện tìm',search),('Bảng / JOIN',joins),('Dữ liệu đọc/ghi',data),('Độ chọn lọc',selectivity),('Chi phí dự kiến',cost)],[1.15,5.35],10)
 p(doc,'Độ chọn lọc = số dòng khớp / số dòng bảng gốc; các tỷ lệ trên chỉ áp dụng dữ liệu SMALL. Chi phí dự kiến là mô hình định tính, không thay cho cost ước lượng của optimizer hay thời gian thực đo.')
page(doc,'6. Phương pháp và môi trường đo ban đầu')
p(doc,'Thực thi ngày 08/12/2026 trên SQL Server 2025 RTM 17.0.1000.7 Enterprise Evaluation, server .\\MSSQLSERVER01, database FitLife_TV2_20261208, compatibility 170, collation Japanese_CI_AS. Bộ gốc 01/02/03 giữ nguyên; không thêm index tuning. SMALL, N = 120, seed = 20602, mốc nghiệp vụ 15/12/2025 20:00 +07:00. Lượng dữ liệu khớp bảng tính và SHA256 seed tại results/03_seed.log; postcheck sau benchmark tại results/04_postcheck.log.')
p(doc,'EXPLAIN (ANALYZE, BUFFERS) thuộc PostgreSQL và không chạy trên SQL Server. Bàn giao này thu bằng chứng tương ứng theo engine thực tế: Actual Execution Plan XML, SET STATISTICS IO ON và SET STATISTICS TIME ON. Không có kết quả EXPLAIN PostgreSQL; muốn đúng cú pháp đó phải có bản chuyển schema/trigger/procedure sang PostgreSQL và đo riêng, ngoài phạm vi script SQL Server hiện tại.')
table(doc,['Yêu cầu quan sát','Bằng chứng SQL Server'],[
('Kế hoạch thực thi và số dòng','507 file .sqlplan của 24 lần đo; mở trong SSMS, xem ActualRows, EstimatedRows, PhysicalOp và StatementSubTreeCost.'),
('Bộ đệm / I/O','Log .log theo Txx-runN; logical reads là số lượt truy cập trang 8 KB, không phải số trang khác nhau hay PostgreSQL buffer hit.'),
('Thời gian','WorkloadMs đo bằng SYSUTCDATETIME trước/sau vùng EXEC, gồm overhead instrumentation XML; không gồm dựng fixture/rollback.'),
('CPU / server time','Messages lưu nguyên bản; RawCpuSumMs/RawElapsedSumMs có thể đếm chồng do procedure/trigger lồng nhau, không dùng làm latency transaction.')],[1.55,4.95])
p(doc,'tools/measure_baseline.ps1 chạy một lượt warm-up không lưu rồi 3 lượt có XML cho từng T. Mỗi lượt mở kết nối, dựng fixture ngoài vùng đo, thực hiện workload, tắt thống kê rồi rollback; trigger và constraints luôn bật. Cache không bị xóa. Dữ liệu fixture đăng ký/mua gói vào 16/12/2025, đặt/tập ngày 17/12/2025. T04 đo mua gói, chưa đo nhánh xuất sản phẩm; nhánh đó đã có test tồn kho riêng.')
p(doc,'ResultRows trong CSV đếm cả result set của fixture, không phải độ chọn lọc workload. ClientTotalMs gồm fixture và truyền/đọc XML, chỉ dùng chẩn đoán harness. Chỉ số milliseconds nhỏ có nhiễu; 3 lần đo là baseline sơ bộ, không suy ra p95 hay cam kết thông lượng.')
page(doc,'7. Số liệu thực đo và nhận xét')
measure=list(csv.DictReader((ROOT/'results/baseline/measurements.csv').open(encoding='utf-8-sig')))
rows=[]
for tid,*_ in tx:
 r=[x for x in measure if x['Transaction']==tid];reads=[int(x['LogicalReads']) for x in r];times=[float(x['WorkloadMs']) for x in r]
 rows.append((tid,str(reads[0]) if len(set(reads))==1 else f'{min(reads)}-{max(reads)}',f'{statistics.median(times):.3f}',f'{min(times):.3f}-{max(times):.3f}',r[0]['PlanFiles']))
table(doc,['Mã','Logical reads / lần','Median ms','Min-max ms','Plan / lần'],rows,[.5,1.5,1,2.5,1],10)
p(doc,'Nguồn tính: results/baseline/measurements.csv, 3 lần/giao tác sau warm-up; thời gian là WorkloadMs có bật XML. Logical reads cộng các dòng STATISTICS IO thường (không cộng lại lob/page-server). Bao gồm cả worktable và truy vấn trong trigger. 1 logical read tương ứng truy cập một trang 8 KB trong buffer pool; không quy đổi tổng này thành dung lượng dataset.')
p(doc,'T04 có 38.090 logical reads/lần; T06 có 30.502 và T07 có 15.236 dù chỉ sửa một lượt. T02 có 1.932 cho đăng ký một hồ sơ. Điều này phù hợp với việc các trigger gọi thủ tục kiểm tra toàn bảng; tối ưu mỗi truy vấn tìm khóa ở ứng dụng chưa giải quyết phần chi phí này.')
p(doc,'T08 chỉ 146 logical reads/lần ở SMALL. Không kết luận scan tốt ở LARGE: số hóa đơn tăng từ 240 lên 4.800 và lịch sử check-in từ 840 lên 16.800 theo bảng tính. T05 còn có kiểm tra chồng lấn lịch bằng self-join; cần xem actual plan trên dữ liệu lớn hơn trước khi chọn thứ tự ưu tiên.')
doc.add_heading('Hướng thử nghiệm tiếp theo',2)
p(doc,'Giữ baseline này làm PA0. PA1 nên giới hạn global validation theo inserted/deleted nhưng vẫn giữ điều kiện chống phantom và khóa phù hợp. Sau đó thử chỉ mục FK GOI_DA_MUA(MaHD,SoDong), LICH_PT(MaGoiMua,TrangThaiPT), LICH_PT(MaNVHLV,BatDau) và HOA_DON(MaCN,TrangThaiHD,ThanhToanLuc), so sánh cả lợi ích đọc và chi phí ghi. Đây là đề xuất, chưa tạo index và chưa có số đo PA1.')
p(doc,'Khi chạy lại SMALL/MEDIUM/LARGE, giữ cùng seed/phiên bản/SET options và workload; đo riêng nhánh PT và bán sản phẩm. Mọi sửa đổi trigger/khóa phải chạy lại 26 ca chức năng và 6 ca hai phiên trước khi so sánh hiệu năng.')
page(doc,'8. Đối chiếu cost ước lượng với actual plan')
p(doc,'Mỗi dòng dưới chọn statement có StatementSubTreeCost lớn nhất trong các plan của lượt đo thứ nhất của giao tác. Đây là đơn vị cost nội bộ của optimizer, không phải milliseconds và không cộng thành chi phí transaction. Operator quan sát là root, hoặc node con gần root nhất có runtime counter khi root không có counter; có thể thuộc truy vấn kiểm tra ở trigger.')
table(doc,['Mã','Cost statement','Node quan sát','Est. rows','Actual rows'],[(r['Transaction'],f"{r['Cost']:.6f}",r['ObservedOp'],f"{float(r['EstimatedRows']):.3f}",(f"{r['ActualRows']:.0f}" if r['ActualRows'] is not None else 'N/A')) for r in plan_summary],[.5,1.3,2.3,1.2,1.2],10)
p(doc,'Nguồn, NodeId và toàn bộ StatementText: results/05_plan_summary.csv. File .sqlplan tương ứng nằm ở results/baseline; mở bằng SSMS để xem các node con, actual executions, số dòng sau bộ lọc và cảnh báo kế hoạch. N/A nghĩa là không có counter runtime, không được diễn giải là 0 dòng. Actual rows có thể bằng 1 với scalar aggregate dù engine đọc nhiều dòng ở phía dưới.')
for r in plan_summary:
 p(doc,r['Transaction']+': '+r['File'])
p(doc,'T01 trả hai result set, nên có thể có hơn một statement đọc đáng chú ý. T04 có nhiều plan từ caller/callee/trigger; chọn cost lớn nhất chỉ giúp tìm nơi cần xem trước. Kết luận về tổng tài nguyên phải dựa trên log IO và vùng thời gian của toàn giao tác ở mục 7, cùng plan chi tiết, thay vì chỉ nhìn root aggregate hoặc một statement.')
doc.save(ROOT/'docs/05_Phan_tich_giao_tac_TV2.docx')
import subprocess, sys
if (ROOT/'tools/restyle_04_e05.py').exists():
 subprocess.run([sys.executable,str(ROOT/'tools/restyle_04_e05.py'),'--refresh-source'],check=True)
if (ROOT/'tools/restyle_05_e05.py').exists():
 subprocess.run([sys.executable,str(ROOT/'tools/restyle_05_e05.py'),'--refresh-source'],check=True)
print('Created two DOCX documents, three diagrams and reference matrix.')
