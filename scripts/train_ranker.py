"""Rebuild veylo-model.json using numpy and scikit-learn. No user data."""
import json,re,base64
from pathlib import Path
import numpy as np
from sklearn.feature_extraction.text import TfidfVectorizer
from sklearn.neural_network import MLPClassifier

html=Path("index.html").read_text()
def rows(label):
    return json.JSONDecoder().raw_decode(html.split(label,1)[1])[0]
data=rows('const services = ')
topics=rows('const cardTopics=')
notes=rows('const topicNotes=')
def terms(text):
    return [w[:5] for w in re.findall('[а-яa-z0-9]{3,}',text.lower().replace('ё','е')) if w not in ('для','или','как','это','хочу','найти','нужно','мне','сайт','сервис','онлайн','можно','если','через','перед','проверьте','вас','есть','что')]
samples=[]
for name,path,cat,desc,_,_,alias,i in data:
    samples.extend([(desc,i),(' '.join([name,alias,desc,cat,topics[i][0]]),i)])
for i,(title,kind,tip) in enumerate(topics):
    samples.extend([(title,i),(title+' '+notes[i][0],i),(notes[i][0],i)])
extra={0:'общаться переписка отправить сообщение',3:'уменьшить вес картинки сжать фотографию файл jpg',11:'изменить фотографию убрать фон обработка фото ретушь',12:'соединить объединить разделить склеить страницы pdf пдф',9:'перевести текст переводчик английский русский',10:'считать решить задачу уравнение график математика',17:'записать мысли заметки записная книжка',18:'написать письмо почта почтовый ящик',28:'созвон встреча видеозвонок коллеги',35:'билет расписание поезд автобус электричка',36:'дешевые билеты самолёт перелёт купить авиабилеты',37:'забронировать гостиницу аренда номер отель',40:'проверка скорости интернета соединение сети',42:'прогноз дождь температура погода завтра ветер',44:'иконки значки svg',45:'шрифт текст типографика',58:'резюме трудоустройство искать работу вакансии',72:'презентация слайды доклад',78:'где посылка отследить доставку трек почтовое отправление',88:'рецепт вкусно приготовить ужин продукты'}
for k,v in extra.items():samples.extend([(v,k)]*3)
vec=TfidfVectorizer(analyzer=terms,max_features=2700,sublinear_tf=True)
X=vec.fit_transform(t for t,_ in samples)
labels=np.array([i for _,i in samples])
net=MLPClassifier(hidden_layer_sizes=(64,),learning_rate_init=.01,max_iter=70,random_state=41,batch_size=128,tol=.0002)
net.fit(X,labels)
def pack(x):
    scale=float(np.max(np.abs(x))/127)
    return [round(scale,9),base64.b64encode(np.rint(x/scale).astype('int8').tobytes()).decode()]
model={'tokens':vec.get_feature_names_out().tolist(),'idf':np.round(vec.idf_,4).tolist(),'classes':net.classes_.tolist(),'hidden':64,'weights':[pack(m) for m in net.coefs_],'bias':[np.round(b,5).tolist() for b in net.intercepts_]}
Path('veylo-model.json').write_text(json.dumps(model,ensure_ascii=False,separators=(',',':')))
tests=['погода на следующую неделю','оформить слайды для выступления','поищу вакансии рядом','что можно приготовить из картошки','подобрать отель на выходные','шрифты для логотипа','почтовый ящик для писем','карта осадков и температура воздуха']
print(X.shape,list(zip(tests,net.predict(vec.transform(tests)))))
