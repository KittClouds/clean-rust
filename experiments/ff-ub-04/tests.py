import unittest
from language import render,decode
from prepare import check

class LanguageTests(unittest.TestCase):
    def setUp(self):
        self.o={'observed_relations':[{'predicate':'AT','args':['e0','e1'],'polarity':True},
            {'predicate':'HOLDS','args':['e0','e2'],'polarity':True},
            {'predicate':'STATE','args':['e0','activation','active'],'polarity':True}],
            'scheduled_observations':[],'tick':0,'complete_slots':[['location','e0'],['location','e2'],['state','e0','activation']]}
        self.c={'entity_names':{'e0':'Mira','e1':'Noel','e2':'Sana','e3':'Kaia'},
            'root_id':'fixture','case_id':'fixture:base','query':['HOLDS','e0','e2'],'negative':False,'label':0}
    def test_all_styles_roundtrip(self):
        for style in range(3):check(self.o,self.c,render(self.o,self.c,style))
    def test_label_does_not_change_text(self):
        for style in range(3):
            self.assertEqual(render(self.o,self.c,style),render(self.o,{**self.c,'label':2},style))
    def test_unknown_stays_unknown_under_negation(self):
        c={**self.c,'query':['HOLDS','e0','e3'],'negative':True,'label':2}
        for style in range(3):check(self.o,c,render(self.o,c,style))
    def test_known_false_and_negative(self):
        for negative,label in [(False,1),(True,0)]:
            c={**self.c,'query':['AT','e0','e2'],'negative':negative,'label':label}
            for style in range(3):check(self.o,c,render(self.o,c,style))
    def test_no_total_state_assumption(self):
        o={**self.o,'observed_relations':[]}
        c={**self.c,'query':['STATE','e0','activation','inactive'],'label':1}
        for style in range(3):check(o,c,render(o,c,style))

if __name__=='__main__':unittest.main()
