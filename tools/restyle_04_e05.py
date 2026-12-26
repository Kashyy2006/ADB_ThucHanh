"""Present task 04 using the same measured E05 layout as task 05.

Load only layout definitions from restyle_05_e05.py, without executing its report
builder or modifying report 05. The native tables retain the original evidence.
"""
from pathlib import Path
import ast, hashlib, json, sys, uuid, zipfile
from lxml import etree
from docx import Document
from docx.shared import Pt
from docx.enum.text import WD_ALIGN_PARAGRAPH
from docx.enum.table import WD_TABLE_ALIGNMENT, WD_CELL_VERTICAL_ALIGNMENT
from docx.oxml import OxmlElement
from docx.oxml.ns import qn

ROOT=Path(__file__).resolve().parents[1]
FONT=ROOT/'tools/assets/lora'
TMP=ROOT/'tmp/e04_restyle';TMP.mkdir(parents=True,exist_ok=True)
OUTPUT=ROOT/'docs/04_Thu_tuc_va_kiem_thu_TV2.docx'
DATA=ROOT/'tools/assets/04_content.json'
if not DATA.exists() or '--refresh-source' in sys.argv:
 original=Document(OUTPUT)
 DATA.write_text(json.dumps({'paragraphs':[p.text for p in original.paragraphs],
  'tables':[[[c.text for c in row.cells] for row in t.rows] for t in original.tables]},ensure_ascii=False,indent=2),encoding='utf8')
source=json.loads(DATA.read_text(encoding='utf8'));paras=source['paragraphs'];tabs=source['tables']
layout_source=(ROOT/'tools/restyle_05_e05.py').read_text(encoding='utf8')
syntax=ast.parse(layout_source)
start=next(i for i,n in enumerate(syntax.body) if isinstance(n,ast.Assign) and isinstance(n.targets[0],ast.Name) and n.targets[0].id=='doc')
end=next(i for i,n in enumerate(syntax.body) if isinstance(n,ast.FunctionDef) and n.name=='p')
helpers=syntax.body[start:end]+[n for n in syntax.body if isinstance(n,ast.FunctionDef) and n.name in {'p','h','labeled','number_list','table','embed_fonts'}]
exec(compile(ast.Module(body=helpers,type_ignores=[]),str(ROOT/'tools/restyle_05_e05.py'),'exec'),globals())
values={}
for node in syntax.body:
 if isinstance(node,ast.Assign) and len(node.targets)==1 and isinstance(node.targets[0],ast.Name):
  try:values[node.targets[0].id]=ast.literal_eval(node.value)
  except (ValueError,TypeError):pass

doc.core_properties.title='Thủ tục và kiểm thử - FitLife Hub'
doc.core_properties.subject='Nhiệm vụ 4 - Stored Procedure và Function'
title=doc.add_paragraph('Thủ tục và kiểm thử','Title');title.alignment=WD_ALIGN_PARAGRAPH.CENTER
sub=doc.add_paragraph('Đồ án thực hành CSDLNC - Nhóm 02','Subtitle');sub.alignment=WD_ALIGN_PARAGRAPH.CENTER
h('1. Tổng quan và phạm vi triển khai',before=0)
for i in [1,3,4]:p(paras[i])
h('2. Cài đặt và chạy lại')
p('Các bước dưới đây được thực hiện lần lượt trên database thử nghiệm riêng. Các script ràng buộc, trigger và dữ liệu của TV1 là tiền đề để cài đặt lớp thủ tục TV2.')
number_list([row[1] for row in tabs[0][1:]])
p(paras[6])
h('3. Mô tả các thủ tục và hàm')
p('Mỗi thủ tục công khai được mô tả theo tác nhân, đầu vào, các bước thực hiện, ngoại lệ và kết quả như cách trình bày quy trình trong E05. Ứng dụng demo gọi trực tiếp các thủ tục usp_TV2_*; phần kiểm tra và tác động của trigger nằm trong cùng transaction với thao tác ghi.')
p('Các chữ ký đầy đủ, kiểu tham số và câu lệnh SQL được định nghĩa trong 04_procedures.sql. Các mã hội viên và chi nhánh phải được backend đối chiếu với phiên người dùng đã xác thực trước khi gọi.')
names=['Tra cứu hội viên và quyền gói','Đăng ký hội viên','Lập hóa đơn','Xác nhận thanh toán','Đặt lịch PT','Hủy và hoàn thành lịch PT','Check-in','Check-out','Báo cáo doanh thu']
mapping=[0,1,2,3,4,None,5,6,7]
for i,(entry,name,index) in enumerate(zip(tabs[1][1:],names,mapping),1):
 proc,contract=entry
 h(f'3.{i}. {name}',2)
 labeled('Thủ tục','dbo.'+proc,11)
 if index is not None:
  actor=values['actors'][index];input_text=values['inputs'][index]
  steps=values['steps'][index];exception=values['exceptions'][index];outcome=values['outcomes'][index]
 else:
  actor='Hội viên yêu cầu hủy, HLV hoặc nhân viên được phân công xác nhận hoàn thành.'
  input_text='MaLichPT, MaHV và TrangThai nhận DA_HUY hoặc HOAN_THANH.'
  steps=['Xác định lịch thuộc hội viên và lấy khóa ghi trong transaction. Nếu lịch đã có đúng trạng thái yêu cầu thì trả lại kết quả đã có.',
   'Chỉ chuyển trạng thái của lịch Đã đặt. Hủy lịch chưa có check-in để trả lại buổi giữ; lịch đã có check-in cần đối soát.',
   'Hoàn thành sau giờ kết thúc và khi có check-in xác minh tham gia. Việc đếm buổi dựa trên chính lịch PT, không ghi thêm lượt sử dụng dịch vụ.']
  exception='Sai chủ lịch, trạng thái không hợp lệ, lịch đã kết thúc hoặc không đáp ứng điều kiện hủy/hoàn thành thì từ chối và rollback.'
  outcome='Trả mã lịch và trạng thái; hủy trả buổi giữ, hoàn thành không trừ buổi thêm lần thứ hai khi yêu cầu được gửi lại.'
 labeled('Tác nhân',actor);labeled('Đầu vào',input_text)
 labeled('Các bước thực hiện');number_list(steps)
 labeled('Ngoại lệ',exception);labeled('Kết quả',outcome)
 labeled('Giao diện đầu vào và đầu ra',contract,11,True)

h('3.10. Hàm tra cứu quyền gói',2)
labeled('Hàm','dbo.fn_TV2_QuyenGoi(MaHV, Luc)',11)
labeled('Bối cảnh','Gói đã mua, hóa đơn nguồn đã thanh toán, hạn gói và lịch sử sử dụng.',11,True)
labeled('Nội dung','Hàm inline trả gói, nhóm quyền, khoảng hiệu lực, số buổi PT, số lượt đã trừ và số lượt còn tại mốc thời gian truyền vào. Gói còn hiệu lực nhưng hết lượt vẫn có trong kết quả để ứng dụng hiển thị.',11,True)
labeled('Kết quả','Một tập dòng gói; các thủ tục tra cứu, đặt PT và check-in dùng tập kết quả này để đối chiếu quyền sử dụng.',11,True)
h('3.11. Thủ tục khóa ghi nội bộ',2)
labeled('Thủ tục','dbo.usp_TV2_KhoaGhi',11)
labeled('Bối cảnh','Các thủ tục ghi của lớp TV2.',11,True)
labeled('Nội dung','Lấy khóa ứng dụng độc quyền FitLife_TV2_Write với LockOwner = Transaction, chờ tối đa 10 giây. Thủ tục chỉ được gọi khi đang có transaction.',11,True)
labeled('Ngoại lệ','Nếu không có transaction hoặc không lấy được khóa thì trả lỗi 51400; không cấp quyền gọi trực tiếp thủ tục này cho role demo.',11,True)

h('4. Transaction, đồng thời và xử lý lỗi')
h('4.1. Phạm vi transaction và rollback',2)
p(paras[12])
h('4.2. Khóa và kiểm soát đồng thời',2)
for i in [13,14]:p(paras[i])
h('4.3. Phân loại lỗi và yêu cầu gửi lại',2)
table(tabs[2],[113,339],11)
p(paras[15])
h('5. Kiểm thử chức năng')
p(paras[18])
table(tabs[3],[68,322,62],10.5,centers=(2,))
for i in [19,20]:p(paras[i])
h('6. Kiểm thử đồng thời')
p(paras[23])
number_list(['Phiên A chạy thao tác ghi trong outer transaction và giữ khóa chưa COMMIT.',
 'Phiên B gửi yêu cầu tranh chấp trên kết nối SQL khác. Harness xác nhận B chưa hoàn tất sau 250 ms.',
 'COMMIT phiên A, chờ kết quả phiên B, rồi kiểm tra bất biến dữ liệu. Kết quả chi tiết được lưu tại results/04_concurrency.csv.'])
table(tabs[4],[312,79,61],11,centers=(1,2))
p(paras[24])
h('7. Giới hạn kế thừa và quyền ứng dụng')
h('7.1. Hóa đơn 0 đồng và hạn gói',2)
p(paras[26])
h('7.2. Kiểu thời gian trong lịch sử hạng',2)
p(paras[27])
h('7.3. Quyền gọi của ứng dụng demo',2)
p(paras[28])
h('8. Tài liệu và tệp bàn giao')
table([['Tài liệu / tệp','Nội dung sử dụng'],
 ['E05/E05.pdf','Nguồn quy trình nghiệp vụ và mẫu trình bày; các QT-02 đến QT-08, QT-10 và các giả định liên quan.'],
 ['04_procedures.sql','Chín thủ tục công khai, hàm inline tra quyền và thủ tục khóa ghi nội bộ.'],
 ['tests/04_procedures_tests.sql','26 ca kiểm thử chức năng, kiểm tra lỗi, yêu cầu lặp và rollback.'],
 ['tests/04_concurrency.ps1','Sáu ca tranh chấp trên hai kết nối SQL thật.'],
 ['results/04_tests.log','Số lỗi kỳ vọng/thực tế và kết quả 26/26 PASS.'],
 ['results/04_concurrency.csv','Kết quả hai phiên, trạng thái chờ khóa và bất biến kiểm tra.'],
 ['results/04_postcheck.log','Kiểm tra lại số dòng 27 bảng SMALL và sáu nhóm ràng buộc sau đo.']], [194,258],10.5)

doc.save(OUTPUT);embed_fonts(OUTPUT)
(TMP/'artifact.md').write_text('Reference: E05/E05.pdf. Use the measured E05 page, typography, native numbering and black-grid table system documented in tmp/e05_restyle/artifact.md. Report 04 uses the same shared layout definitions as report 05; preserve its SQL API, 26 functional cases, six concurrency cases and stated limitations. Four OFL Lora faces are embedded. Reference PDF, report 05, SQL and raw results are unchanged.\n',encoding='utf8')
print('Restyled report 04 with E05 typography, narrative procedure descriptions and embedded Lora.')
