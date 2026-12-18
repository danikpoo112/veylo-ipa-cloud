"""Offline regression tests for the catalog link checker."""
import subprocess
import unittest
from unittest.mock import patch
import check_links as links


@patch('check_links.socket.gethostbyname',return_value='93.184.216.34')
@patch('check_links.subprocess.run')
class Checks(unittest.TestCase):
    def test_head_fallback(self,run,dns):
        for status in ('403','418','404','410','405','406','500','502','504'):
            run.side_effect=[subprocess.CompletedProcess([],0,status),subprocess.CompletedProcess([],63,'200')]
            self.assertEqual(links.check('example.org'),('example.org',status,'200'))
            args=run.call_args.args[0]
            self.assertIn('--max-filesize',args)
            self.assertNotIn('--head',args)
            self.assertIn('example.org:443:93.184.216.34',args)

    def test_no_follow_or_retry(self,run,dns):
        for status in ('200','302','429','451','503'):
            run.reset_mock()
            run.return_value=subprocess.CompletedProcess([],0,status)
            self.assertEqual(links.check('example.org'),('example.org',status,''))
            run.assert_called_once()
            self.assertNotIn('--location',run.call_args.args[0])

    def test_timeout_preserves_head(self,run,dns):
        run.side_effect=[subprocess.CompletedProcess([],0,'404'),subprocess.TimeoutExpired('curl',17)]
        self.assertEqual(links.check('example.org'),('example.org','404','network error'))
        self.assertNotEqual(links.classify('network error'),links.classify('404'))

    def test_classification(self,run,dns):
        self.assertEqual(links.classify('503'),'Сбой сервера')
        self.assertEqual(links.classify('403'),'Запрос ограничен')
        self.assertEqual(links.classify('410'),'Страница не найдена')
        self.assertEqual(links.classify('302'),'Перенаправление не проверено')

    def test_local(self,run,dns):
        dns.return_value='127.0.0.1'
        self.assertEqual(links.check('example.org'),('example.org','skipped',''))
        run.assert_not_called()


if __name__=='__main__':
    unittest.main()
